# Plain text + simple HTML emails for in-app notifications and parent reports.
class NotificationMailer < ApplicationMailer
  # Email copy of an in-app Notification, sent to the user's own address.
  def notification_email(notification)
    @notification = notification
    @user = notification.user
    @title = notification.title
    @body = notification.body
    mail(to: @user.email, subject: "[BrainSpark] #{@title}")
  end

  # Message to a student's parent (uses the parent_email on the student's profile).
  def parent_email(student, title, body)
    @student = student
    @title = title
    @body = body
    mail(to: student.student_profile.parent_email, subject: "[BrainSpark] #{title} - #{student.name}")
  end
end
