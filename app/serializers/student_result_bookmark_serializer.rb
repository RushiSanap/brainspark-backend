# A bookmarked question. object: Bookmark. options: exam_question: ExamQuestion (from a published exam, may be nil if no longer visible)
class StudentResultBookmarkSerializer < BaseSerializer
  def as_json(*)
    eq = options[:exam_question]
    data = { id: object.id, question_id: object.question_id, exam_id: eq&.exam_id || object.exam_id, exam_title: eq&.exam&.title,
             note: object.note, created_at: time(object.created_at), question: nil }
    return data unless eq

    visibility = Results::Visibility.new(eq.exam)
    data[:question] = StudentQuestionSerializer.new(eq.question_version, exam_question: eq, include_key: visibility.answers?,
                                                                         include_solution: visibility.solutions?).as_json
    data
  end
end
