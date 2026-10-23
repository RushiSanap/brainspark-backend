module Exams
  # POST /exams/:id/unpublish - back to draft. Only before the window starts and while nobody has an attempt.
  class Unpublish < BaseService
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
        raise UnprocessableError, 'Only published exams can be unpublished.' unless @exam.published?
        raise UnprocessableError, 'The exam window has already started.' if @now >= @exam.window_start_at
        raise UnprocessableError, 'Students have already started this exam.' if @exam.attempts.exists?

        @exam.update!(status: 'draft', published_at: nil)
      end
      Messages.broadcast(@exam, kind: 'exam_cancelled', title: "Exam withdrawn: #{@exam.title}",
                                body: "#{@exam.title} has been withdrawn for changes. You will be notified when it is scheduled again.")
      @exam
    end
  end
end
