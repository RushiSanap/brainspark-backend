module Questions
  # Deletes a question, whatever its status, unless it was ever used in an exam (409): past exams and results keep it, so it can
  # only be archived.
  class Destroy < BaseService
    # nil when the question can be deleted, otherwise [reason, message].
    def self.blocker(question)
      return unless question.usage_count.positive? || question.exam_questions.exists?

      [:in_use, "This question has been used in an exam and cannot be deleted.#{' Archive it instead.' unless question.archived?}"]
    end

    def initialize(question:, user:)
      super()
      @question = question
      @user = user
    end

    def call
      raise CanCan::AccessDenied unless Questions::Access.can_delete?(@user, @question)

      blocker = self.class.blocker(@question)
      raise ConflictError, blocker.last if blocker

      @question.destroy!
      @question
    end
  end
end
