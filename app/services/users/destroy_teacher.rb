module Users
  # Deletes a teacher for good, but only when nothing refers to them. A teacher who created questions, exams, exam
  # templates or announcements, resolved objections or left audit entries stays (ConflictError, HTTP 409): the work and
  # the history must keep an author, so the way out is deactivating. Subject and batch assignments, sessions and
  # notifications go with the teacher.
  class DestroyTeacher < BaseService
    def self.usage(user)
      new(user: user, actor: nil).usage
    end

    def initialize(user:, actor:)
      super()
      @user = user
      @actor = actor
    end

    def usage
      counted('question', Question.where(created_by_id: @user.id).count) +
        counted('question version', QuestionVersion.where(created_by_id: @user.id).count) +
        counted('exam', Exam.where(creator_id: @user.id).count) +
        counted('exam template', ExamTemplate.where(creator_id: @user.id).count) +
        counted('announcement', Announcement.where(author_id: @user.id).count) +
        counted('resolved objection', Objection.where(resolved_by_id: @user.id).count) +
        counted('audit entry', AuditLog.where(actor_id: @user.id).count, 'audit entries')
    end

    def call
      raise UnprocessableError, 'Only teachers can be deleted here.' unless @user.teacher?
      raise UnprocessableError, 'You cannot delete your own account.' if @actor && @user.id == @actor.id

      used = usage
      if used.any?
        raise ConflictError, "Teacher '#{@user.name}' cannot be deleted because they have activity on record (#{used.to_sentence}). " \
                             'Deactivate the teacher instead: they can no longer log in and everything they made is kept.'
      end

      @user.destroy!
    end

    private

    def counted(word, count, plural = nil)
      return [] if count.zero?

      [count == 1 ? "1 #{word}" : "#{count} #{plural || "#{word}s"}"]
    end
  end
end
