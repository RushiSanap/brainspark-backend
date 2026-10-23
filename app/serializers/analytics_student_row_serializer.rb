# One rostered student in the summary lists (absent / started / submitted ...). object: ExamStudent selected through
# Analytics::Roster (aliases u, sp, b, l, la, rs).
class AnalyticsStudentRowSerializer < BaseSerializer
  SELECT = <<~SQL.squish.freeze
    exam_students.id, exam_students.student_id, exam_students.compensatory_minutes,
    u.name AS student_name, u.username AS student_username, sp.roll_number AS roll_number,
    b.id AS eff_batch_id, b.name AS batch_name, b.batch_type AS batch_type, l.id AS eff_location_id, l.name AS location_name,
    la.id AS attempt_id, la.status AS attempt_status, la.started_at AS attempt_started_at, la.submitted_at AS attempt_submitted_at,
    rs.score AS score, rs.max_score AS max_score, rs.rank_overall AS rank_overall
  SQL

  def as_json(*)
    r = object
    {
      student: { id: r.student_id, name: r[:student_name], username: r[:student_username], roll_number: r[:roll_number] },
      batch: r[:eff_batch_id] && { id: r[:eff_batch_id], name: r[:batch_name], batch_type: r[:batch_type] },
      location: r[:eff_location_id] && { id: r[:eff_location_id], name: r[:location_name] },
      status: r[:attempt_status] || 'not_started',
      attempt_id: r[:attempt_id],
      started_at: time(r[:attempt_started_at]),
      submitted_at: time(r[:attempt_submitted_at]),
      compensatory_minutes: r.compensatory_minutes,
      score: r[:score]&.to_f,
      max_score: r[:max_score]&.to_f,
      rank_overall: r[:rank_overall]
    }
  end

  private

  def time(value)
    value&.in_time_zone&.iso8601
  end
end
