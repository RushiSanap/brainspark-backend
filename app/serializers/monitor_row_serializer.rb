# One student on the live monitoring board. object: ExamStudent selected through Monitoring::Board.
# options: state:, remaining_seconds:, total_questions:, now:
class MonitorRowSerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity
    r = object
    {
      student: { id: r.student_id, name: r[:student_name], username: r[:student_username], roll_number: r[:roll_number] },
      batch: r[:eff_batch_id] && { id: r[:eff_batch_id], name: r[:batch_name] },
      location: r[:location_name],
      state: options[:state],
      attempt_id: r[:attempt_id],
      attempt_number: r[:attempt_number],
      answered: r[:attempt_id] ? r[:answered_count].to_i : 0,
      total_questions: options[:total_questions],
      current_part: r[:current_part_id] && { id: r[:current_part_id], name: r[:current_part_name] },
      remaining_seconds: options[:remaining_seconds],
      started_at: time(r[:attempt_started_at]),
      submitted_at: time(r[:attempt_submitted_at]),
      last_heartbeat_at: time(r[:last_heartbeat_at]),
      seconds_since_heartbeat: seconds_since(r[:last_heartbeat_at]),
      ip_address: r[:attempt_ip],
      user_agent: r[:attempt_user_agent],
      violation_count: r[:attempt_id] ? r[:violation_count].to_i : 0,
      pause_count: r[:attempt_id] ? r[:pause_count].to_i : 0,
      extra_seconds: r[:attempt_id] ? r[:extra_seconds].to_i : 0,
      compensatory_minutes: r.compensatory_minutes,
      retest_pending: r.retest_attempt_number.present? && r[:attempt_number].to_i < r.retest_attempt_number
    }
  end

  private

  # Raw selected timestamps come back as UTC Times; render them in the app time zone like every other timestamp.
  def time(value)
    value&.in_time_zone&.iso8601
  end

  def seconds_since(value)
    value && [(options[:now] - value).round, 0].max
  end
end
