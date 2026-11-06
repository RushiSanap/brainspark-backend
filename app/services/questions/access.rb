module Questions
  # Who may see and touch which questions. Admin: everything. Teacher: only subjects assigned to them.
  # Students never reach these services (controllers require staff).
  module Access
    module_function

    def can_write?(user, subject_id)
      return true if user.admin?
      return false unless user.teacher?

      user.teacher_subjects.exists?(subject_id: subject_id)
    end

    def assert_write!(user, subject_id)
      raise CanCan::AccessDenied unless can_write?(user, subject_id)
    end

    # Teachers can only delete their own questions; admin any.
    def can_delete?(user, question)
      user.admin? || (user.teacher? && question.created_by_id == user.id && can_write?(user, question.subject_id))
    end

    # Restricts a question relation to those the user may see. Admin: everything. Teacher: only the subjects assigned to
    # them (every class, any author, drafts included). Anyone else: nothing.
    # An imported question (waiting for its owner's decision) is visible only to its owner and to admins.
    def visible(user, scope)
      return scope if user.admin?
      return scope.none unless user.teacher?

      mine = scope.where(subject_id: user.teacher_subjects.select(:subject_id))
      mine.where.not(status: 'imported').or(mine.where(created_by_id: user.id))
    end

    # Restricts a question relation to those the user may edit.
    def writable(user, scope)
      return scope if user.admin?
      return scope.none unless user.teacher?

      scope.where(subject_id: user.teacher_subjects.select(:subject_id))
    end
  end
end
