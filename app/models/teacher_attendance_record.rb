# A teacher's mark for one day, kept by an admin.
class TeacherAttendanceRecord < ApplicationRecord
  STATUSES = AttendanceRecord::STATUSES

  belongs_to :user
  belongs_to :marked_by, class_name: 'User'

  validates :date, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :user_id, uniqueness: { scope: :date }
end
