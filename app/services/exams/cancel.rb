module Exams
  # POST /exams/:id/cancel - marks the exam cancelled and tells the roster. Not possible once the exam has finished.
  class Cancel < BaseService
    def initialize(exam:, user:, reason: nil)
      super()
      @exam = exam
      @user = user
      @reason = reason.presence
    end

    def call
      Access.new(@user).authorize!(@exam)
      raise UnprocessableError, 'This exam is already cancelled.' if @exam.cancelled?
      raise UnprocessableError, 'This exam has already finished and cannot be cancelled.' if @exam.phase == 'closed'

      was_published = @exam.published?
      @exam.update!(status: 'cancelled', cancelled_at: Time.current)
      if was_published
        body = ["#{@exam.title} scheduled for #{Messages.stamp(@exam.window_start_at)} has been cancelled.", @reason].compact.join(' ')
        Messages.broadcast(@exam, kind: 'exam_cancelled', title: "Exam cancelled: #{@exam.title}", body: body)
      end
      @exam
    end
  end
end
