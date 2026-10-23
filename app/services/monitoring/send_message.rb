module Monitoring
  # In-app message from staff to the students of an exam (kind 'exam_message', never emailed).
  # student_ids narrows the audience (ids outside the roster, or outside a teacher's batches, are ignored);
  # without it everybody on the (visible) roster gets the message. Returns the number of students notified.
  class SendMessage < BaseService
    def initialize(exam:, title:, body:, student_ids: nil, batch_ids: nil)
      super()
      @exam = exam
      @title = title.to_s.strip
      @body = body.to_s.strip
      @student_ids = Array(student_ids).map(&:to_i).presence
      @batch_ids = batch_ids
      raise UnprocessableError, 'title is required' if @title.empty?
      raise UnprocessableError, 'body is required' if @body.empty?
    end

    def call
      rel = User.where(id: @exam.exam_students.select(:student_id))
      rel = rel.where(id: @student_ids) if @student_ids
      rel = rel.where(id: StudentProfile.where(batch_id: @batch_ids).select(:user_id)) unless @batch_ids.nil?
      Notifications::Broadcast.call(users: rel, kind: 'exam_message', title: @title, body: @body,
                                    data: { exam_id: @exam.id }, email: false)
    end
  end
end
