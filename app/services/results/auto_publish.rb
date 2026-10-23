module Results
  # Runs after an attempt has been evaluated: for `immediate` exams the first result publishes the exam's results; once
  # results are visible, each newly evaluated student is notified (once).
  class AutoPublish < BaseService
    def initialize(attempt:, result:, now: Time.current) # rubocop:disable Lint/MissingSuper
      @attempt = attempt
      @result = result
      @now = now
    end

    def call
      exam = @attempt.exam.reload
      return unless exam.published?

      if exam.result_publish_mode_immediate? && exam.results_published_at.nil?
        Exam.where(id: exam.id, results_published_at: nil).update_all(results_published_at: @now) # rubocop:disable Rails/SkipsModelValidations
        exam.reload
      end
      Notifier.call(exam: exam, student_ids: [@result.student_id], skip_notified: true) if exam.results_published?
    end
  end
end
