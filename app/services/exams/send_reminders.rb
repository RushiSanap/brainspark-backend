module Exams
  # Sends the 24 hour and 1 hour `exam_reminder` notifications, exactly once per student per reminder.
  # Called every 5 minutes by ExamReminderJob. A reminder is due while the (per-student) start is within its lead time
  # (24h: 23h-24h away, 1h: up to 1h away); the claim is an atomic UPDATE on exam_students.reminder_*_sent_at, so
  # repeated or concurrent runs never double send.
  class SendReminders < BaseService
    REMINDERS = [
      { column: :reminder_24h_sent_at, label: 'in 24 hours', window: 'day_before', lead: 24.hours, from: 23.hours },
      { column: :reminder_1h_sent_at, label: 'in 1 hour', window: 'hour_before', lead: 1.hour, from: 0 }
    ].freeze

    def initialize(now: Time.current)
      super()
      @now = now
    end

    def call
      REMINDERS.sum { |reminder| send_reminder(reminder) }
    end

    private

    def send_reminder(reminder)
      start_sql = 'COALESCE(exam_students.window_start_override_at, exams.window_start_at)'
      rows = ExamStudent.joins(:exam).where(exams: { status: 'published' }).where(reminder[:column] => nil)
                        .where("#{start_sql} > ? AND #{start_sql} <= ?", @now + reminder[:from], @now + reminder[:lead])
                        .includes(:exam).to_a
      rows.group_by(&:exam_id).sum { |_exam_id, list| deliver(list, reminder) }
    end

    def deliver(list, reminder)
      claimed = list.select { |row| ExamStudent.where(id: row.id, reminder[:column] => nil).update_all(reminder[:column] => @now) == 1 } # rubocop:disable Rails/SkipsModelValidations
      return 0 if claimed.empty?

      exam = claimed.first.exam
      claimed.group_by(&:window_start_at).sum do |start, rows|
        Notifications::Broadcast.call(users: User.where(id: rows.map(&:student_id)), kind: 'exam_reminder',
                                      title: "Reminder: #{exam.title} starts #{reminder[:label]}",
                                      body: Messages.reminder_body(exam, reminder[:label], start),
                                      data: { exam_id: exam.id, window: reminder[:window] }, email: true)
      end
    end
  end
end
