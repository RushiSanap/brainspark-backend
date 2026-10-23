module Questions
  # Status transitions: mark_ready, flag_review, archive, unarchive. Each returns the Question.
  class Lifecycle
    def initialize(question:, user:)
      @question = question
      @user = user
    end

    def self.mark_ready(question:, user:)
      new(question: question, user: user).mark_ready
    end

    def self.flag_review(question:, user:, reason:)
      new(question: question, user: user).flag_review(reason)
    end

    def self.archive(question:, user:)
      new(question: question, user: user).archive
    end

    def self.unarchive(question:, user:)
      new(question: question, user: user).unarchive
    end

    def mark_ready
      Questions::Access.assert_write!(@user, @question.subject_id)
      raise UnprocessableError, 'This question is archived. Unarchive it first.' if @question.archived?

      errors = readiness_errors
      raise UnprocessableError, errors if errors.any?

      @question.update!(status: 'ready', review_reason: nil)
      @question
    end

    # Any staff member may flag a question for review.
    def flag_review(reason)
      raise UnprocessableError, 'Please give a reason for the review.' if reason.to_s.strip.empty?
      raise UnprocessableError, 'This question is archived. Unarchive it first.' if @question.archived?

      @question.update!(status: 'needs_review', review_reason: reason.to_s.strip.first(255))
      @question
    end

    def archive
      Questions::Access.assert_write!(@user, @question.subject_id)
      @question.update!(status: 'archived', archived_at: @question.archived_at || Time.current)
      @question
    end

    # Goes back to "ready" when the question is complete, otherwise to "draft".
    def unarchive
      Questions::Access.assert_write!(@user, @question.subject_id)
      raise UnprocessableError, 'This question is not archived.' unless @question.archived?

      status = readiness_errors.empty? ? 'ready' : 'draft'
      @question.update!(status: status, archived_at: nil)
      @question
    end

    def self.readiness_errors_for(question)
      Questions::Readiness.errors(answer_type: question.answer_type, content: {}, base: question.current_version,
                                  target_exam_count: question.target_exams.size)
    end

    private

    def readiness_errors
      self.class.readiness_errors_for(@question)
    end
  end
end
