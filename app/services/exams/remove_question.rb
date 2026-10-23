module Exams
  # DELETE /exams/:id/questions/:exam_question_id
  class RemoveQuestion < BaseService
    def initialize(exam:, user:, exam_question_id:)
      super()
      @exam = exam
      @access = Access.new(user)
      @id = exam_question_id
    end

    def call
      @access.authorize!(@exam)
      Guard.draft!(@exam)
      Exam.transaction do
        eq = @exam.exam_questions.find(@id)
        eq.destroy!
        Reposition.call(exam: @exam.reload)
        eq
      end
    end
  end
end
