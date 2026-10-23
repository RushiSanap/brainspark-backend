module Results
  # Tells students (and their parents) that results are out. With skip_notified the students who already got a
  # `result_published` notification for this exam are skipped, so automatic paths never notify twice.
  class Notifier < BaseService
    KIND = 'result_published'.freeze

    def initialize(exam:, student_ids:, skip_notified: true) # rubocop:disable Lint/MissingSuper
      @exam = exam
      @student_ids = student_ids
      @skip_notified = skip_notified
    end

    def call
      ids = @student_ids.to_a.uniq
      ids -= already_notified(ids) if @skip_notified
      return 0 if ids.empty?

      Notifications::Broadcast.call(users: User.where(id: ids), kind: KIND, title: "Results published: #{@exam.title}",
                                    body: "Your result for #{@exam.title} is now available.", data: { exam_id: @exam.id }, parents: true)
    end

    private

    def already_notified(ids)
      Notification.where(user_id: ids, kind: KIND).where("data ->> 'exam_id' = ?", @exam.id.to_s).pluck(:user_id)
    end
  end
end
