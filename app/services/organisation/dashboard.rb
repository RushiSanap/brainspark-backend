module Organisation
  # Counts for the admin / teacher home screens. Always returns every key (zeros when empty).
  #   Organisation::Dashboard.call(user: current_user)
  class Dashboard < BaseService
    QUESTION_STATUSES = %w[draft ready needs_review archived].freeze
    EXAM_PHASES = %w[draft upcoming open closed cancelled].freeze

    def initialize(user:)
      super()
      @user = user
    end

    def call
      @user.admin? ? admin_stats : teacher_stats
    end

    private

    def admin_stats
      {
        students: user_counts('student'),
        teachers: user_counts('teacher'),
        locations: Location.where(active: true).count,
        classes: Course.where(active: true).count,
        batches: Batch.where(active: true).count,
        questions_by_status: question_counts(Question.all),
        exams_by_phase: exam_counts(Exam.all),
        unread_notifications: @user.notifications.unread.count
      }
    end

    def teacher_stats
      batch_ids = @user.teacher_batches.pluck(:batch_id)
      subject_ids = @user.teacher_subjects.pluck(:subject_id)
      {
        students: { total: active_students(batch_ids).count, active: active_students(batch_ids).count },
        batches: batch_ids.size,
        subjects: subject_ids.size,
        questions_by_status: question_counts(Question.where(subject_id: subject_ids)),
        exams_by_phase: exam_counts(Exam.where(creator_id: @user.id)),
        unread_notifications: @user.notifications.unread.count
      }
    end

    def active_students(batch_ids)
      User.where(role: 'student', active: true).joins(:student_profile).where(student_profiles: { batch_id: batch_ids })
    end

    def user_counts(role)
      counts = User.where(role: role).group(:active).count
      { total: counts.values.sum, active: counts.fetch(true, 0) }
    end

    def question_counts(scope)
      QUESTION_STATUSES.index_with(0).merge(scope.group(:status).count)
    end

    def exam_counts(scope)
      counts = EXAM_PHASES.index_with(0)
      scope.select(:id, :status, :window_start_at, :hard_end_at).find_each { |exam| counts[exam.phase] += 1 }
      counts
    end
  end
end
