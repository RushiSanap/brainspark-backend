module Analytics
  # One question of an exam as a student answered it: the question itself (for staff, with the answer key) and the student's
  # answer in the attempt that counts for them.
  class StudentQuestion < BaseService
    def initialize(access:, student:, exam_id:, exam_question_id:)
      super()
      @access = access
      @student = student
      @exam = access.exam_scope.find(exam_id)
      @exam_question = @exam.exam_questions.find(exam_question_id)
    end

    def call
      response = Response.where(attempt_id: CountedAttempts.subquery(exam_ids: [@exam.id], student_id: @student.id))
                         .find_by(exam_question_id: @exam_question.id)
      {
        exam_question_id: @exam_question.id,
        position: @exam_question.position,
        answer: {
          outcome: response&.outcome,
          selected_options: response ? response.selected_options.sort : [],
          numeric_value: response&.numeric_value&.to_f,
          marks_awarded: response&.marks_awarded&.to_f
        },
        question: QuestionVersionSerializer.new(@exam_question.question_version).as_json
      }
    end
  end
end
