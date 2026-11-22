module Attendance
  # Saves the day's marks for teachers, kept by the admin who marks them.
  class SaveTeachers < BaseService
    def initialize(user:, date:, records:)
      super()
      @user = user
      @date = date
      @records = records
    end

    def call
      TeacherAttendanceRecord.transaction do
        @records.each do |r|
          rec = TeacherAttendanceRecord.find_or_initialize_by(user_id: r[:user_id], date: @date)
          rec.update!(status: r[:status], marked_by: @user)
        end
      end
      @records.size
    end
  end
end
