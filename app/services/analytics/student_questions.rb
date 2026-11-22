module Analytics
  # Several questions of an exam as one student answered them, in one request: the same shape as StudentQuestion, in exam order.
  class StudentQuestions < BaseService
    MAX = 200

    def initialize(access:, student:, exam_id:, exam_question_ids:)
      super()
      @student = student
      @exam = access.exam_scope.find(exam_id)
      @ids = Array(exam_question_ids).map(&:to_i).uniq.first(MAX)
    end

    def call
      questions = @exam.exam_questions.where(id: @ids).includes(:question_version).to_a
      responses = Response.where(attempt_id: CountedAttempts.subquery(exam_ids: [@exam.id], student_id: @student.id),
                                 exam_question_id: questions.map(&:id)).index_by(&:exam_question_id)
      questions.map { |eq| payload(eq, responses[eq.id]) }
    end

    private

    def payload(exam_question, response)
      {
        exam_question_id: exam_question.id,
        position: exam_question.position,
        answer: {
          outcome: response&.outcome,
          selected_options: response ? response.selected_options.sort : [],
          numeric_value: response&.numeric_value&.to_f,
          marks_awarded: response&.marks_awarded&.to_f
        },
        question: QuestionVersionSerializer.new(exam_question.question_version).as_json
      }
    end
  end
end
