module Analytics
  # Who may see which analytics. Admin: everything. Teacher: exams they created; lists of people are limited to students
  # in the batches of their assigned classes that study their subject. Students never get here.
  class Access
    attr_reader :user

    def initialize(user)
      raise CanCan::AccessDenied unless user&.staff?

      @user = user
    end

    delegate :admin?, to: :user

    def exam_scope
      admin? ? Exam.all : Exam.where(creator_id: user.id)
    end

    def exam!(id)
      exam = Exam.find(id)
      raise CanCan::AccessDenied unless admin? || exam.creator_id == user.id

      exam
    end

    # nil means "no restriction" (admin); an array (possibly empty) restricts people lists to those batches.
    def people_batch_ids
      return nil if admin?

      @people_batch_ids ||= user.teaching_batch_ids
    end

    def batch!(id)
      batch = Batch.find(id)
      raise CanCan::AccessDenied unless admin? || people_batch_ids.include?(batch.id)

      batch
    end

    def student!(id)
      student = User.where(role: 'student').find(id)
      raise CanCan::AccessDenied unless admin? || people_batch_ids.include?(student.student_profile&.batch_id)

      student
    end

    def student_allowed?(student_id)
      return true if admin?

      StudentProfile.exists?(user_id: student_id, batch_id: people_batch_ids)
    end
  end
end
