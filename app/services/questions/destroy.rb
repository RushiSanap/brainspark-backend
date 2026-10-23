module Questions
  # Deletes a question that has never been used in any exam. Otherwise raises ConflictError (409): archive instead.
  class Destroy < BaseService
    def initialize(question:, user:)
      super()
      @question = question
      @user = user
    end

    def call
      raise CanCan::AccessDenied unless Questions::Access.can_delete?(@user, @question)
      if @question.usage_count.positive? || @question.exam_questions.exists?
        raise ConflictError, 'This question has been used in an exam and cannot be deleted. Archive it instead.'
      end

      @question.destroy!
      @question
    end
  end
end
