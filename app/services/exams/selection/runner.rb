module Exams
  module Selection
    # Shared engine behind pool preview, generate and regenerate. For every spec (one per part):
    #   normalize -> drop unlocked random questions (unless keep_existing_random) -> plan -> pool -> pick -> persist.
    # persist: false never writes (pool preview). strict: true raises InsufficientPool when a rule cannot be met.
    class Runner
      PartResult = Struct.new(:part, :spec, :plan, :result, :existing_count, :to_generate, :removed, :created, :taxonomy, :pool_size,
                              keyword_init: true)

      def initialize(exam:, access:, specs:, persist:, strict:, keep_existing_random: false, rng: Random.new, previous_ids: []) # rubocop:disable Metrics/ParameterLists
        @exam = exam
        @access = access
        @specs = specs
        @persist = persist
        @strict = strict
        @keep_random = keep_existing_random
        @rng = rng
        @previous_ids = previous_ids
        @taxonomy = Taxonomy.new
        @removed_eq_ids = []
        @picked_question_ids = []
      end

      def call
        raise UnprocessableError, 'Provide at least one selection.' if @specs.blank?

        @specs.map { |raw| run_part(raw) }
      end

      private

      def run_part(raw) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
        part_id = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h['part_id'] : (raw[:part_id] || raw['part_id'])
        part = @exam.parts.find { |p| p.id.to_s == part_id.to_s }
        raise ActiveRecord::RecordNotFound, "Part #{part_id} not found in this exam" unless part

        spec = Normalizer.call(raw, default_scope: default_scope(part))
        spec[:count] ||= part.question_count
        raise UnprocessableError, "Part #{part.name}: count is required" unless spec[:count]&.positive?

        authorize_scope!(part, spec)
        removing = @keep_random ? [] : part.exam_questions.where(source: 'random', locked: false).to_a
        @removed_eq_ids.concat(removing.map(&:id))
        destroy_removed(removing) if @persist
        build_result(part, spec, removing)
      end

      def build_result(part, spec, removing) # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
        kept_ids = part.exam_questions.where.not(id: removing.map(&:id)).pluck(:question_id)
        existing = Candidate.from_scope(Question.where(id: kept_ids))
        to_generate = [spec[:count] - existing.size, 0].max
        whole = spec[:distribution_basis] == 'whole_exam'
        plan = Plan.new(spec: spec, total: whole ? spec[:count] : to_generate, existing: whole ? existing : [], cap: to_generate)
        pool = Pool.new(exam: @exam, spec: spec, subject_id: part.subject_id, allowed_subject_ids: @access.subject_ids,
                        exclude_ids: exclude_ids)
        candidates = pool.candidates
        picker = Picker.new(plan: plan, candidates: candidates, fallback: spec[:fallback], rng: @rng, taxonomy: @taxonomy,
                            prefer_least_used: spec.dig(:filters, :prefer_least_used),
                            previous_ids: @previous_ids + removing.map(&:question_id))
        result = picker.call
        raise InsufficientPool, result.shortages if @strict && result.shortages.any? && spec[:fallback] != 'accept_fewer'

        @picked_question_ids.concat(result.picks.map { |p| p.candidate.id })
        created = persist(part, spec, plan, result)
        PartResult.new(part: part, spec: spec, plan: plan, result: result, existing_count: existing.size, to_generate: to_generate,
                       removed: removing.map(&:question_id), created: created, taxonomy: @taxonomy, pool_size: candidates.size)
      end

      def default_scope(part)
        part.subject_id ? { level: 'subject', ids: [part.subject_id] } : nil
      end

      def authorize_scope!(part, spec)
        @access.assert_subjects!([part.subject_id].compact)
        @access.assert_subjects!(@taxonomy.subject_ids_for(spec[:scope][:level], spec[:scope][:ids]))
      end

      def exclude_ids
        ExamQuestion.where(exam_id: @exam.id).where.not(id: @removed_eq_ids).pluck(:question_id) + @picked_question_ids
      end

      def destroy_removed(removing)
        removing.each(&:destroy!)
      end

      def persist(part, spec, plan, result) # rubocop:disable Metrics/AbcSize
        return [] unless @persist

        questions = Question.where(id: result.picks.map { |p| p.candidate.id }).index_by(&:id)
        order = plan.cells.each_with_index.to_h { |c, i| [c.key, i] }
        picks = result.picks.sort_by.with_index { |p, i| [order[p.cell.key], i] }
        created = picks.each_with_index.map do |pick, i|
          question = questions.fetch(pick.candidate.id)
          attrs = { exam: @exam, exam_part: part, question: question, question_version_id: question.current_version_id,
                    position: 1_000_000 + i, source: 'random', rule_key: pick.cell.key }
          ExamQuestion.create!(attrs.merge(Marking.question_defaults(@exam, part, question)))
        end
        rule = @exam.selection_rules.find_or_initialize_by(exam_part_id: part.id)
        rule.update!(config: spec, position: part.position)
        created
      end
    end
  end
end
