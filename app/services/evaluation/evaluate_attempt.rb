module Evaluation
  # Evaluation::EvaluateAttempt.call(attempt: Attempt) -> Result (nil for unfinished attempts and for demo exams)
  # Fills response.outcome / marks_awarded, creates or updates the Result (score, counts, accuracy, time, breakdown) and keeps
  # Question#attempt_count / correct_count in step: the previous outcome of each response is backed out first, so calling this
  # again (re-evaluation, job retries) never double counts. Does NOT compute ranks (see RankExam / ReevaluateExam).
  # bump_version: true is used by ReevaluateExam to increment result.evaluation_version.
  class EvaluateAttempt < BaseService
    ATTEMPTED = %w[correct wrong partial].freeze

    def initialize(attempt:, bump_version: false) # rubocop:disable Lint/MissingSuper
      @attempt = attempt
      @bump_version = bump_version
    end

    def call
      return nil unless @attempt.finished?

      exam = @attempt.exam
      return nil if exam.is_demo?

      result = nil
      Attempt.transaction do
        @attempt.lock!
        result = evaluate(exam)
      end
      result
    end

    private

    def evaluate(exam)
      responses = @attempt.responses.includes(exam_question: [:exam_part, :question_version, { question: %i[section chapter topic] }]).to_a
      scored = responses.map { |r| [r, Scorer.call(exam: exam, exam_question: r.exam_question, response: r)] }
      update_question_stats(scored)
      write_responses(scored)
      write_result(exam, scored)
    end

    def update_question_stats(scored) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      deltas = Hash.new { |h, k| h[k] = [0, 0] }
      scored.each do |response, mark|
        old = response.outcome
        new = mark.outcome
        qid = response.exam_question.question_id
        deltas[qid][0] += (ATTEMPTED.include?(new) ? 1 : 0) - (ATTEMPTED.include?(old) ? 1 : 0)
        deltas[qid][1] += (new == 'correct' ? 1 : 0) - (old == 'correct' ? 1 : 0)
      end
      deltas.each do |qid, (attempts, corrects)|
        next if attempts.zero? && corrects.zero?

        Question.where(id: qid).update_all(['attempt_count = attempt_count + ?, correct_count = correct_count + ?', attempts, corrects]) # rubocop:disable Rails/SkipsModelValidations
      end
    end

    def write_responses(scored)
      scored.group_by { |_r, m| [m.outcome, m.marks] }.each do |(outcome, marks), pairs|
        stale = pairs.reject { |r, _| r.outcome == outcome && r.marks_awarded == marks }.map { |r, _| r.id }
        Response.where(id: stale).update_all(outcome: outcome, marks_awarded: marks, updated_at: Time.current) if stale.any? # rubocop:disable Rails/SkipsModelValidations
      end
    end

    def write_result(exam, scored) # rubocop:disable Metrics/AbcSize
      counted = scored.select { |_r, m| m.counted }
      rows = counted.map { |r, m| Breakdown::Row.new(exam_question: r.exam_question, mark: m, time_spent: r.time_spent_seconds) }
      tally = counted.map { |_r, m| m.outcome }.tally
      attempted = tally.fetch('correct', 0) + tally.fetch('wrong', 0) + tally.fetch('partial', 0)

      result = Result.find_or_initialize_by(attempt_id: @attempt.id)
      snapshot_group(result)
      result.assign_attributes(
        exam_id: exam.id, student_id: @attempt.student_id,
        score: counted.sum { |_r, m| m.marks }, max_score: counted.sum { |r, _m| r.exam_question.marks.to_d },
        correct_count: tally.fetch('correct', 0), wrong_count: tally.fetch('wrong', 0), partial_count: tally.fetch('partial', 0),
        unattempted_count: tally.fetch('unattempted', 0),
        accuracy: attempted.zero? ? nil : (tally.fetch('correct', 0) * 100.0 / attempted).round(2),
        time_taken_seconds: time_taken, breakdown: Breakdown.call(rows), evaluated_at: Time.current,
        evaluation_version: next_version(result)
      )
      result.save!
      result
    end

    # The batch/location the student belonged to when first evaluated stay on the result (ranks use the snapshot).
    def snapshot_group(result)
      return if result.batch_id

      batch = @attempt.student.student_profile&.batch
      result.batch_id = batch&.id
      result.location_id ||= batch&.course&.location_id
    end

    def next_version(result)
      return 1 if result.new_record?

      @bump_version ? result.evaluation_version + 1 : result.evaluation_version
    end

    def time_taken
      return nil unless @attempt.submitted_at

      [(@attempt.submitted_at - @attempt.started_at - @attempt.total_paused_seconds).round, 0].max
    end
  end
end
