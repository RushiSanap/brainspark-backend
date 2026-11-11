module Exams
  module Selection
    # POST /exams/:id/questions/:eqid/replace { mode: 'random' | 'manual', question_id? }
    # random: another question from the SAME rule cell (rule_key: same topic/chapter + difficulty), falling back to the
    #         same topic then chapter + difficulty of the question being replaced.
    # manual: swaps in the given question.
    # Position, part and lock are kept. The exam question row is reused (so history stays attached).
    class Replace < BaseService
      def initialize(exam:, user:, exam_question_id:, mode:, question_id: nil, rng: Random.new, avoid_ids: []) # rubocop:disable Metrics/ParameterLists
        super()
        @exam = exam
        @access = Access.new(user)
        @id = exam_question_id
        @mode = mode.to_s
        @question_id = question_id
        @rng = rng
        @avoid_ids = avoid_ids
      end

      def call
        @access.authorize!(@exam)
        Guard.draft!(@exam)
        Exam.transaction do
          @exam.lock!
          @eq = @exam.exam_questions.includes(:question, :exam_part).find(@id)
          case @mode
          when 'random' then replace_random
          when 'manual' then replace_manual
          else raise UnprocessableError, "mode must be 'random' or 'manual'."
          end
          @eq.reload
        end
      end

      private

      def replace_manual
        raise UnprocessableError, 'question_id is required for a manual replacement.' if @question_id.blank?

        question = Question.usable_in_exams.find_by(id: @question_id) or raise UnprocessableError,
                                                                               'That question is not ready or is not objective.'
        raise UnprocessableError, 'That question is already in this exam.' if @exam.exam_questions.exists?(question_id: question.id)

        validate_part!(question)
        @access.assert_subjects!([question.subject_id])
        swap!(question, source: 'manual', rule_key: nil)
      end

      def replace_random # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
        old = @eq.question
        cell, candidates = rule_candidates(old)
        candidates = simple_pool(old, :topic) if candidates.blank? && @eq.rule_key.blank?
        candidates = simple_pool(old, :chapter) if candidates.blank?
        raise UnprocessableError, 'No other question matches the same topic/chapter and difficulty.' if candidates.blank?

        fresh = candidates.reject { |c| @avoid_ids.include?(c.id) }
        pick = choose(fresh.presence || candidates)
        question = Question.find(pick.id)
        swap!(question, source: 'random', rule_key: @eq.rule_key.presence || cell&.key || "topic:#{old.topic_id}|#{old.difficulty}")
      end

      def swap!(question, source:, rule_key:)
        Swap.call(@eq, question, source: source, rule_key: rule_key)
      end

      def validate_part!(question)
        part = @eq.exam_part
        if part.subject_id && part.subject_id != question.subject_id
          raise UnprocessableError, 'That question belongs to a different subject than this part.'
        end

        raise UnprocessableError, "That question is outside this exam's class or scope." unless @exam.permits_question?(question)
      end

      def exclude_ids
        @exam.exam_questions.pluck(:question_id)
      end

      # The stored rule's cell for this question's rule_key, with candidates from the rule's pool.
      def rule_candidates(old) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
        rule = @exam.selection_rules.find_by(exam_part_id: @eq.exam_part_id)
        return [nil, []] unless rule && @eq.rule_key.present?

        part = @eq.exam_part
        spec = Normalizer.call(rule.config.merge('part_id' => part.id), default_scope: nil)
        plan = Plan.new(spec: spec, total: spec[:count] || part.question_count)
        cell = plan.cells.find { |c| c.key == @eq.rule_key }
        return [nil, []] unless cell

        pool = Pool.new(exam: @exam, spec: spec, subject_id: part.subject_id, allowed_subject_ids: @access.subject_ids,
                        exclude_ids: exclude_ids)
        @prefer_least_used = spec.dig(:filters, :prefer_least_used)
        [cell, pool.candidates.select { |c| cell.match?(c) && c.id != old.id }]
      rescue UnprocessableError
        [nil, []]
      end

      def simple_pool(old, level)
        rel = @exam.restrict_to_scope(Question.usable_in_exams.where.not(current_version_id: nil)).where(difficulty: old.difficulty)
        rel = rel.where("#{level}_id" => old.public_send("#{level}_id")).where.not(id: exclude_ids)
        rel = rel.where(subject_id: @access.subject_ids) if @access.subject_ids
        Candidate.from_scope(rel)
      end

      def choose(candidates)
        shuffled = candidates.shuffle(random: @rng)
        @prefer_least_used ? shuffled.each_with_index.min_by { |c, i| [c.usage_count.to_i, i] }.first : shuffled.first
      end
    end
  end
end
