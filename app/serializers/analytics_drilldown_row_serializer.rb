# One student's response to one exam question. object: Result selected through Analytics::QuestionStudents.
class AnalyticsDrilldownRowSerializer < BaseSerializer
  def as_json(*)
    r = object
    {
      student: { id: r.student_id, name: r[:student_name], username: r[:student_username], roll_number: r[:roll_number] },
      batch: r[:eff_batch_id] && { id: r[:eff_batch_id], name: r[:batch_name] },
      location: r[:location_name],
      attempt_id: r.attempt_id,
      selected_options: r[:selected_options] || [],
      numeric_value: r[:numeric_value]&.to_f,
      outcome: r[:outcome],
      marks_awarded: r[:marks_awarded]&.to_f,
      time_spent_seconds: r[:time_spent_seconds].to_i,
      response_status: r[:response_status]
    }
  end
end
