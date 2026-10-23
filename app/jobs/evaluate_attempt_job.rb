# Evaluates one finished attempt. Enqueued by Attempts::Finalizer (inline in the test environment).
# Ranks are refreshed right away when the exam shows results immediately, in tests, and when this was the last open attempt;
# otherwise they are refreshed by ReevaluateExam when results are published.
class EvaluateAttemptJob < ApplicationJob
  queue_as :default

  def perform(attempt_id)
    attempt = Attempt.find_by(id: attempt_id)
    return unless attempt&.finished?

    result = Evaluation::EvaluateAttempt.call(attempt: attempt)
    return unless result

    exam = attempt.exam
    Evaluation::RankExam.call(exam: exam) if rank_now?(exam)
    Results::AutoPublish.call(attempt: attempt, result: result)
  end

  private

  def rank_now?(exam)
    Rails.env.test? || exam.result_publish_mode_immediate? || !exam.attempts.open_attempts.exists?
  end
end
