module Results
  # Hides the results again (e.g. to fix an answer key). The exam switches to manual publishing so that the scheduled
  # publisher does not immediately undo it; call Results::Publish when ready.
  class Unpublish < BaseService
    def initialize(exam:) # rubocop:disable Lint/MissingSuper
      @exam = exam
    end

    def call
      @exam.update!(results_published_at: nil, result_publish_mode: 'manual')
      @exam
    end
  end
end
