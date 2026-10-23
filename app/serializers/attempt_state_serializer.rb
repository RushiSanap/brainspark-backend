# Light attempt status used by heartbeat / pause / events / submit responses (no questions).
# object: Attempt. options: now:
class AttemptStateSerializer < BaseSerializer
  def as_json(*)
    now = options[:now] || Time.current
    clock = Attempts::Clock.new(object, now: now)
    rules = Attempts::Rules.new(object, clock)
    {
      id: object.id, status: clock.paused? ? 'paused' : object.status,
      remaining_seconds: clock.remaining_seconds, server_now: time(now),
      effective_end_at: time(object.effective_end_at), submitted_at: time(object.submitted_at), submit_reason: object.submit_reason,
      current_exam_question_id: object.current_exam_question_id, can_submit_now: rules.can_submit_now?,
      violation_count: object.violation_count, parts: part_remaining(object, clock)
    }
  end

  private

  def part_remaining(attempt, clock)
    return [] unless attempt.exam.part_wise_timing

    Attempts::PartTiming.new(attempt, clock).parts.map { |p| { id: p.part.id, status: p.status, remaining_seconds: p.remaining_seconds } }
  end
end
