# object: ExamPart; options: selected: Integer (questions currently in the part)
class ExamPartSerializer < BaseSerializer
  def as_json(*)
    part = object
    {
      id: part.id, name: part.name, position: part.position,
      subject: part.subject && { id: part.subject.id, name: part.subject.name },
      question_count: part.question_count, duration_minutes: part.duration_minutes, shares_timer: part.shares_timer,
      marks_per_question: part.marks_per_question&.to_f, negative_marks: part.negative_marks&.to_f,
      selected_count: options[:selected] || part.exam_questions.size
    }
  end
end
