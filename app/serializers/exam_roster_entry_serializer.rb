# One student of an exam roster.
# object: User; options: via: { student_id => ['grade','batch','individual'] }, rows: { student_id => ExamStudent } (published exams)
class ExamRosterEntrySerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/CyclomaticComplexity
    user = object
    profile = user.student_profile
    batch = profile&.batch
    course = batch&.course
    row = options.dig(:rows, user.id)
    {
      student_id: user.id, name: user.name, username: user.username, roll_number: profile&.roll_number, active: user.active,
      batch: batch && { id: batch.id, name: batch.name, batch_type: batch.batch_type },
      grade: course && { id: course.grade.id, level: course.grade.level, name: course.grade.name },
      location: course && { id: course.location.id, name: course.location.name },
      via: options.dig(:via, user.id) || [], on_roster: !row.nil?,
      overrides: row && overrides(row)
    }
  end

  private

  def overrides(row)
    { compensatory_minutes: row.compensatory_minutes, allow_past_hard_end: row.allow_past_hard_end,
      window_start_override_at: time(row.window_start_override_at), hard_login_override_at: time(row.hard_login_override_at),
      hard_end_override_at: time(row.hard_end_override_at), source: row.source }
  end
end
