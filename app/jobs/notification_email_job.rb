# Emails the copy of an in-app notification and records emailed_at. Safe to run twice: it never sends a second email.
class NotificationEmailJob < ApplicationJob
  queue_as :default
  # enqueued inside the publishing transaction: send only once that transaction has committed
  self.enqueue_after_transaction_commit = true

  def perform(notification_id)
    notification = Notification.includes(:user).find_by(id: notification_id)
    return if notification.nil? || notification.emailed_at.present?

    user = notification.user
    return if user.email.blank? || !user.active?

    NotificationMailer.notification_email(notification).deliver_now
    notification.update_columns(emailed_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end
end
