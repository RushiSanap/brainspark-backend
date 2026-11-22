require 'csv'

module Attendance
  # The marks of one batch between two dates as CSV: one row per student per session.
  class ExportCsv < BaseService
    HEADERS = ['Batch', 'Date', 'Session', 'Student', 'Roll number', 'Mark'].freeze

    def initialize(batch:, from:, to:)
      super()
      @batch = batch
      @from = from
      @to = to
    end

    def call
      records = AttendanceRecord.joins(:attendance_session).includes(:user, :attendance_session)
                                .where(attendance_sessions: { batch_id: @batch.id, date: @from..@to })
                                .order('attendance_sessions.date', 'attendance_sessions.period', 'users.name')
      rolls = StudentProfile.where(user_id: records.map(&:user_id)).pluck(:user_id, :roll_number).to_h
      CSV.generate do |out|
        out << HEADERS
        records.each do |r|
          out << [@batch.name, r.attendance_session.date.iso8601, r.attendance_session.period, r.user.name, rolls[r.user_id], r.status]
        end
      end
    end
  end
end
