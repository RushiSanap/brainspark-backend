module Exams
  # POST /exams/:id/publish
  #   1. runs Exams::Validate (errors block, warnings do not)
  #   2. freezes the paper: every exam question points at its question's CURRENT version
  #   3. status published + published_at, builds the roster (Exams::SyncRoster)
  #   4. records question usage (Questions::UsageTracker.record_exam_use, when available)
  #   5. notifies every rostered student (kind exam_scheduled)
  # 2-5 run in the same transaction: if any step fails, nothing is published and the staff member can try again.
  class Publish < BaseService
    def initialize(exam:, user:, now: Time.current)
      super()
      @exam = exam
      @user = user
      @now = now
    end

    def call
      Access.new(@user).authorize!(@exam)
      Exam.transaction do
        @exam.lock!
        raise UnprocessableError, 'Only draft exams can be published.' unless @exam.draft?

        report = Validate.call(exam: @exam, now: @now)
        raise PublishBlocked, report unless report.can_publish?

        RefreshVersions.call(exam: @exam)
        @exam.update!(status: 'published', published_at: @now)
        SyncRoster.call(exam: @exam)
        after_publish
      end
      @exam
    end

    private

    def after_publish
      question_ids = @exam.exam_questions.pluck(:question_id)
      if defined?(Questions::UsageTracker) && Questions::UsageTracker.respond_to?(:record_exam_use)
        Questions::UsageTracker.record_exam_use(question_ids: question_ids)
      end
      Messages.broadcast(@exam, kind: 'exam_scheduled', title: "New exam: #{@exam.title}", body: Messages.scheduled_body(@exam))
    end
  end
end
