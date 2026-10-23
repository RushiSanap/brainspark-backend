# Runs every 5 minutes (config/schedule.yml). See Exams::SendReminders for the exactly-once rules.
class ExamReminderJob < ApplicationJob
  queue_as :default

  def perform
    Exams::SendReminders.call
  end
end
