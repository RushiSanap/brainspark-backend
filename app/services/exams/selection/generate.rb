module Exams
  module Selection
    # POST /exams/:id/selection/generate
    #   Exams::Selection::Generate.call(exam:, user:, selections: [raw_spec, ...], keep_existing_random: false)
    # Questions already in the part (manual, locked, and - with keep_existing_random - earlier random ones) are excluded
    # from the pool and count toward the part total. Unlocked random questions of the part are re-picked.
    # All parts succeed or none does.
    class Generate < BaseService
      def initialize(exam:, user:, selections:, keep_existing_random: false, rng: Random.new, previous_ids: []) # rubocop:disable Metrics/ParameterLists
        super()
        @exam = exam
        @access = Access.new(user)
        @selections = selections
        @keep_random = keep_existing_random
        @rng = rng
        @previous_ids = previous_ids
      end

      def call
        @access.authorize!(@exam)
        Exams::Guard.draft!(@exam)
        Exam.transaction do
          @exam.lock!
          results = Runner.new(exam: @exam, access: @access, specs: @selections, persist: true, strict: true,
                               keep_existing_random: @keep_random, rng: @rng, previous_ids: @previous_ids).call
          Reposition.call(exam: @exam.reload)
          results
        end
      end
    end
  end
end
