# One question of the solution review. object: Response (finished attempt, published results).
# options: exam: Exam (or context: Student::ResultContext), number:, objection: Objection|nil, option_order:
# The correct answer is included only when exam.show_answers, the solution only when exam.show_solutions.
class StudentResultReviewSerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/AbcSize
    visibility = Results::Visibility.new(exam)
    eq = object.exam_question
    data = {
      number: options[:number], exam_question_id: eq.id, part_id: eq.exam_part_id,
      question: StudentQuestionSerializer.new(eq.question_version, exam_question: eq, number: options[:number],
                                                                   option_order: options[:option_order],
                                                                   include_key: visibility.answers?,
                                                                   include_solution: visibility.solutions?).as_json,
      your_answer: { selected_options: object.selected_options, numeric_value: object.numeric_value&.to_f },
      status: object.status, outcome: object.outcome, marks_awarded: object.marks_awarded&.to_f, max_marks: eq.marks.to_f,
      time_spent_seconds: object.time_spent_seconds, dropped_mode: eq.dropped_mode,
      objection: objection_payload
    }
    data[:correct_answer] = correct_answer(eq) if visibility.answers?
    data
  end

  private

  def exam = options[:exam] || options.fetch(:context).exam

  def correct_answer(exam_question)
    key = exam_question.effective_key
    { correct_options: key[:correct_options], numeric_answer: key[:numeric_answer]&.to_f,
      numeric_min: key[:numeric_min]&.to_f, numeric_max: key[:numeric_max]&.to_f }
  end

  def objection_payload
    objection = options[:objection]
    return nil unless objection

    { id: objection.id, status: objection.status, reason: objection.reason, resolution_note: objection.resolution_note,
      created_at: time(objection.created_at), resolved_at: time(objection.resolved_at) }
  end
end
