module Exams
  # PATCH /exams/:id - basic details, pattern & marking, behaviour settings, schedule and result settings.
  #   draft                       everything
  #   published, before the start details, schedule, behaviour and result settings (students are notified of new times);
  #                               questions, marks and pattern are frozen
  #   window open / finished      only hard_end_at (extension only) and result / objection settings
  class Update < BaseService
    # grade_ids: the exam's classes, when sent. remove_outside: also remove questions a changed class or scope leaves outside.
    def initialize(exam:, user:, attrs:, now: Time.current, grade_ids: nil, remove_outside: false) # rubocop:disable Metrics/ParameterLists
      super()
      @exam = exam
      @user = user
      @access = Access.new(user)
      @attrs = Schedule.parse_times(attrs.to_h.symbolize_keys.slice(*Attributes.permitted(user)))
      @now = now
      @grade_ids = grade_ids
      @remove_outside = remove_outside
    end

    def call
      @access.authorize!(@exam)
      raise UnprocessableError, 'A cancelled exam cannot be changed.' if @exam.cancelled?

      Exam.transaction do
        @exam.lock!
        @exam.assign_attributes(@attrs)
        enforce_phase_rules!
        reconcile_marking
        Schedule.fill_defaults(@exam) if Schedule.changed?(@exam) && @exam.window_start_at
        check_references!
        check_single_subject!
        ScopeRules.call(exam: @exam, grade_ids: @grade_ids, remove_outside: @remove_outside)
        @exam.save!
        after_save
      end
      @exam
    end

    private

    def allowed_fields
      return Attributes.permitted(@user) if @exam.draft?

      @now < @exam.window_start_at_was ? Attributes::BEFORE_START : Attributes::AFTER_START
    end

    def enforce_phase_rules!
      return if @exam.draft?

      forbidden = @exam.changed.map(&:to_sym) - allowed_fields - %i[updated_at]
      if forbidden.any?
        @exam.restore_attributes
        raise UnprocessableError, "These fields cannot be changed now: #{forbidden.join(', ')}. " \
                                  'Questions and marks are frozen once an exam is published; after the window opens only the hard end ' \
                                  '(extension), result and objection settings can change.'
      end
      check_extension!
      check_future! if @now < @exam.window_start_at_was
    end

    def check_extension!
      return unless @exam.hard_end_at_changed? && @exam.hard_end_at_was && @exam.hard_end_at < @exam.hard_end_at_was
      return unless @now >= @exam.window_start_at_was

      raise UnprocessableError, 'After the window opens the hard end time can only be extended.'
    end

    def check_future!
      return unless @exam.window_start_at_changed? && @exam.window_start_at <= @now

      raise UnprocessableError, 'The new start time must be in the future.'
    end

    def reconcile_marking
      return unless @exam.draft?

      Marking.reconcile!(@exam, @attrs.keys & %i[total_questions total_marks marks_per_question])
    end

    def check_references!
      return unless @exam.target_exam_id_changed? && @exam.target_exam_id

      raise UnprocessableError, 'Unknown target exam.' unless TargetExam.unscoped.exists?(@exam.target_exam_id)
    end

    def check_single_subject!
      return unless @exam.category_changed? && Attributes::SINGLE_SUBJECT_CATEGORIES.include?(@exam.category) && @exam.parts.size > 1

      raise UnprocessableError, 'A single-subject exam has exactly one part. Remove the extra parts first.'
    end

    def after_save
      changed = @exam.saved_changes.keys.map(&:to_sym)
      Marking.reapply!(@exam) if @exam.draft? && changed.intersect?(Attributes::MARKING_FIELDS)
      return unless @exam.published? && changed.intersect?(Schedule::FIELDS + [:duration_minutes])

      Messages.broadcast(@exam, kind: 'exam_rescheduled', title: "Exam rescheduled: #{@exam.title}", body: Messages.rescheduled_body(@exam))
    end
  end
end
