# Emails a student's parent (parent_email on the student profile). Skips silently when there is no address.
class ParentEmailJob < ApplicationJob
  queue_as :default
  self.enqueue_after_transaction_commit = true

  def perform(student_id, _kind, title, body)
    student = User.includes(:student_profile).find_by(id: student_id, role: 'student')
    return if student&.student_profile&.parent_email.blank?

    NotificationMailer.parent_email(student, title, body).deliver_now
  end
end
