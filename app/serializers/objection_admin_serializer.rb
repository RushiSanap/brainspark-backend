# An objection as staff see it. object: Objection (preload student: { student_profile: :batch } and :resolved_by).
class ObjectionAdminSerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/AbcSize
    student = object.student
    profile = student.student_profile
    {
      id: object.id,
      exam_question_id: object.exam_question_id,
      student: { id: student.id, name: student.name, username: student.username, roll_number: profile&.roll_number,
                 batch: profile&.batch && { id: profile.batch.id, name: profile.batch.name } },
      reason: object.reason,
      status: object.status,
      resolution_note: object.resolution_note,
      resolved_by: object.resolved_by && { id: object.resolved_by.id, name: object.resolved_by.name },
      resolved_at: time(object.resolved_at),
      created_at: time(object.created_at)
    }
  end
end
