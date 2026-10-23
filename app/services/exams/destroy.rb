module Exams
  # DELETE /exams/:id - drafts only.
  class Destroy < BaseService
    def initialize(exam:, user:)
      super()
      @exam = exam
      @user = user
    end

    def call
      Access.new(@user).authorize!(@exam)
      raise UnprocessableError, 'Only draft exams can be deleted. Cancel a published exam instead.' unless @exam.draft?

      Exam.transaction do
        @exam.exam_students.delete_all
        @exam.destroy!
      end
      @exam
    end
  end
end
