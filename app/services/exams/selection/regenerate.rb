module Exams
  module Selection
    # POST /exams/:id/selection/regenerate { part_ids?: [] }
    # Re-picks every UNLOCKED random question using the stored rules: each one is swapped for another question from its own
    # rule cell (its rule_key), so the distribution, difficulty mix and positions stay as generated. Locked and manual
    # questions stay. Questions used before are avoided when the pool allows it; a slot with no alternative keeps its question.
    class Regenerate < BaseService
      PartResult = Struct.new(:part, :regenerated, :unchanged, :kept_locked, :kept_manual, :questions, keyword_init: true)

      def initialize(exam:, user:, part_ids: nil, rng: Random.new)
        super()
        @exam = exam
        @user = user
        @access = Access.new(user)
        @part_ids = part_ids&.map(&:to_i)
        @rng = rng
        @taxonomy = Taxonomy.new
      end

      def call
        @access.authorize!(@exam)
        Guard.draft!(@exam)
        rules = @exam.selection_rules.includes(:exam_part).to_a
        rules = rules.select { |r| @part_ids.include?(r.exam_part_id) } if @part_ids
        raise UnprocessableError, 'There are no stored selection rules to regenerate from.' if rules.empty?

        Exam.transaction do
          @exam.lock!
          results = rules.map { |rule| regenerate_part(rule) }
          Reposition.call(exam: @exam.reload)
          results
        end
      end

      private

      def regenerate_part(rule)
        part = rule.exam_part
        eqs = part.exam_questions.where(source: 'random', locked: false).includes(:question, :exam_part).order(:position).to_a
        spec = Normalizer.call(rule.config.merge('part_id' => part.id))
        @access.assert_subjects!(@taxonomy.subject_ids_for(spec[:scope][:level], spec[:scope][:ids]))
        plan = Plan.new(spec: spec, total: spec[:count] || part.question_count)
        pools = build_pools(part, spec, eqs)
        taken = Set.new
        changed = eqs.count { |exam_question| regenerate_one(exam_question, spec, plan, pools, taken) }
        PartResult.new(part: part, regenerated: changed, unchanged: eqs.size - changed,
                       kept_locked: part.exam_questions.where(locked: true).count,
                       kept_manual: part.exam_questions.where(source: 'manual').count, questions: eqs.map(&:reload))
      end

      # fresh: never in this exam before; any: may repeat an old question when nothing else is left.
      def build_pools(part, spec, eqs)
        in_exam = ExamQuestion.where(exam_id: @exam.id)
        kept = in_exam.where.not(id: eqs.map(&:id)).pluck(:question_id)
        build = lambda { |exclude|
          Pool.new(exam: @exam, spec: spec, subject_id: part.subject_id, allowed_subject_ids: @access.subject_ids,
                   exclude_ids: exclude).candidates
        }
        { fresh: build.call(in_exam.pluck(:question_id)), any: build.call(kept) }
      end

      def regenerate_one(exam_question, spec, plan, pools, taken)
        cell = plan.cells.find { |c| c.key == exam_question.rule_key }
        pick = cell && (choose(spec, pools[:fresh], cell, taken, exam_question) || choose(spec, pools[:any], cell, taken, exam_question))
        if pick
          taken << pick.id
          moved = pick.id != exam_question.question_id
          Swap.call(exam_question, Question.find(pick.id), source: 'random', rule_key: exam_question.rule_key)
          return moved
        end
        Replace.call(exam: @exam, user: @user, exam_question_id: exam_question.id, mode: 'random', rng: @rng, avoid_ids: taken.to_a)
        true
      rescue UnprocessableError
        false
      end

      def choose(spec, candidates, cell, taken, exam_question)
        matches = candidates.select { |c| cell.match?(c) && taken.exclude?(c.id) && c.id != exam_question.question_id }
        Picker.order(matches, rng: @rng, prefer_least_used: spec.dig(:filters, :prefer_least_used)).first
      end
    end
  end
end
