module Exams
  # Server-side permission rules for the exam builder.
  #   admin   - everything
  #   teacher - only exams they created; subjects limited to teacher_subjects; batches/students limited to the batches of their assigned classes that study their subject
  #   student - nothing
  class Access
    attr_reader :user

    def initialize(user)
      @user = user
    end

    delegate :admin?, to: :user
    delegate :teacher?, to: :user
    delegate :staff?, to: :user

    def manage?(exam)
      admin? || (teacher? && exam.creator_id == user.id)
    end

    def authorize!(exam)
      raise CanCan::AccessDenied unless manage?(exam)

      exam
    end

    # Exams the user may see in lists.
    def visible_exams(relation = Exam.all)
      admin? ? relation : relation.where(creator_id: user.id)
    end

    # nil means "unrestricted".
    def subject_ids
      return nil if admin?

      @subject_ids ||= user.teacher_subjects.pluck(:subject_id)
    end

    def batch_ids
      return nil if admin?

      @batch_ids ||= user.teaching_batch_ids
    end

    def assert_subjects!(ids)
      return if subject_ids.nil?

      raise CanCan::AccessDenied unless (Array(ids).compact - subject_ids).empty?
    end

    def assert_batches!(ids)
      return if batch_ids.nil?

      raise CanCan::AccessDenied unless (Array(ids).compact - batch_ids).empty?
    end

    def template_manageable?(template)
      admin? || template.creator_id == user.id
    end
  end
end
