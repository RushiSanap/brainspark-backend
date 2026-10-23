# Runs every minute (config/schedule.yml). Safety net for attempts nobody touched: finalizes attempts past their end time
# or the exam hard end, and pauses attempts whose heartbeat was lost (pause mode). Every request also does this lazily,
# so correctness never depends on this job.
class AttemptSweeperJob < ApplicationJob
  queue_as :default

  CANDIDATES_SQL = <<~SQL.squish.freeze
    attempts.effective_end_at <= CAST(:now AS timestamp)
    OR COALESCE(exam_students.hard_end_override_at, exams.hard_end_at) <= CAST(:now AS timestamp)
    OR (exams.timer_mode = 'pause' AND attempts.status = 'in_progress'
        AND COALESCE(attempts.last_heartbeat_at, attempts.started_at) < CAST(:now AS timestamp) - (exams.heartbeat_timeout_seconds * INTERVAL '1 second'))
  SQL

  def perform(now = Time.current)
    now = Time.zone.parse(now) if now.is_a?(String)
    handled = 0
    candidates(now).find_each do |attempt|
      Attempts::Refresh.call(attempt: attempt, now: now)
      handled += 1
    rescue StandardError => e
      Rails.logger.error("AttemptSweeper failed for attempt #{attempt.id}: #{e.class}: #{e.message}")
    end
    handled
  end

  private

  def candidates(now)
    Attempt.open_attempts.joins(:exam)
           .joins('LEFT JOIN exam_students ON exam_students.exam_id = attempts.exam_id AND exam_students.student_id = attempts.student_id')
           .where(CANDIDATES_SQL, now: now)
           .select('attempts.*')
  end
end
