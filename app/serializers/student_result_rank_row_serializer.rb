# One row of the full rank list (exams with result_visibility full_list). object: Result. options: me_id: student id
class StudentResultRankRowSerializer < BaseSerializer
  def as_json(*)
    student = object.student
    {
      rank: object.rank_overall, student_id: student.id, name: student.name, roll_number: student.student_profile&.roll_number,
      batch: object.batch&.name, score: object.score.to_f, max_score: object.max_score.to_f,
      percentile: object.percentile&.to_f, accuracy: object.accuracy&.to_f, time_taken_seconds: object.time_taken_seconds,
      is_me: student.id == options[:me_id]
    }
  end
end
