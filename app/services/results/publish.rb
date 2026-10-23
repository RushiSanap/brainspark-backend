module Results
  # Publishes the results of an exam: re-evaluates and re-ranks first (so published numbers are current), stamps
  # results_published_at, notifies students and parents. Idempotent: an already published exam is left alone.
  #   Results::Publish.call(exam:, notify: true, reevaluate: true, only_new: false, now:)
  # only_new: true (automatic paths) never notifies a student twice for the same exam.
  class Publish < BaseService
    Outcome = Struct.new(:exam, :already_published, :notified, :results_count, :pending_attempts, keyword_init: true)

    def initialize(exam:, notify: true, reevaluate: true, only_new: false, now: Time.current) # rubocop:disable Lint/MissingSuper
      @exam = exam
      @notify = notify
      @reevaluate = reevaluate
      @only_new = only_new
      @now = now
    end

    def call
      raise UnprocessableError, 'Demo exams have no results to publish.' if @exam.is_demo?
      raise UnprocessableError, 'Only a published exam can have its results published.' unless @exam.published?
      return outcome(true, 0) if @exam.results_published?

      Evaluation::ReevaluateExam.call(exam: @exam) if @reevaluate
      @exam.update!(results_published_at: @now)
      notified = @notify ? Notifier.call(exam: @exam, student_ids: @exam.results.pluck(:student_id), skip_notified: @only_new) : 0
      outcome(false, notified)
    end

    private

    def outcome(already, notified)
      Outcome.new(exam: @exam, already_published: already, notified: notified, results_count: @exam.results.count,
                  pending_attempts: @exam.attempts.open_attempts.count)
    end
  end
end
