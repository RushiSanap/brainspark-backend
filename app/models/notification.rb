class Notification < ApplicationRecord
  belongs_to :user

  validates :kind, :title, presence: true

  scope :unread, -> { where(read_at: nil) }
  scope :recent, -> { order(created_at: :desc) }

  def read? = read_at.present?

  # Creates an in-app notification and, when the user has an email, queues an email.
  def self.deliver(user, kind:, title:, body: nil, data: {}, email: true)
    notification = create!(user: user, kind: kind, title: title, body: body, data: data)
    NotificationEmailJob.perform_later(notification.id) if email && user.email.present? && defined?(NotificationEmailJob)
    notification
  end
end
