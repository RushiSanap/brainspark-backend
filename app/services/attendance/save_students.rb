module Attendance
  # Saves one batch register: a status for each student listed, creating the register on first save.
  class SaveStudents < BaseService
    def initialize(user:, batch:, date:, period:, records:)
      super()
      @user = user
      @batch = batch
      @date = date
      @period = period
      @records = records
    end

    def call
      session = AttendanceSession.find_or_initialize_by(batch: @batch, date: @date, period: @period)
      session.taken_by = @user
      allowed = @batch.student_profiles.joins(:user).where(users: { active: true }).pluck(:user_id).to_set
      AttendanceSession.transaction do
        session.save!
        @records.each do |r|
          raise UnprocessableError, "#{r[:user_id]} is not in this batch" unless allowed.include?(r[:user_id])

          rec = AttendanceRecord.find_or_initialize_by(attendance_session: session, user_id: r[:user_id])
          rec.update!(status: r[:status])
        end
      end
      session
    end
  end
end
