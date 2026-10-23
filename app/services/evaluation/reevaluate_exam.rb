module Evaluation
  # Evaluation::ReevaluateExam.call(exam: Exam) -> Integer (number of attempts evaluated)
  # Re-runs EvaluateAttempt (with a version bump) for every finished attempt of the exam, using each ExamQuestion's
  # effective_key and dropped_mode, then recomputes ranks and percentiles (RankExam). Safe to run repeatedly: question
  # statistics are corrected incrementally, never double counted. Demo exams are skipped.
  # Used before publishing, after answer-key changes and when objections are resolved.
  class ReevaluateExam < BaseService
    def initialize(exam:) # rubocop:disable Lint/MissingSuper
      @exam = exam
    end

    def call
      return 0 if @exam.is_demo?

      count = 0
      @exam.attempts.where(status: %w[submitted auto_submitted]).find_each do |attempt|
        count += 1 if EvaluateAttempt.call(attempt: attempt, bump_version: true)
      end
      RankExam.call(exam: @exam)
      count
    end
  end
end
