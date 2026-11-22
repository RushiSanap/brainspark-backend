# A student's status in one register.
class AttendanceRecord < ApplicationRecord
  STATUSES = %w[present absent late excused].freeze

  belongs_to :attendance_session
  belongs_to :user

  validates :status, inclusion: { in: STATUSES }
  validates :user_id, uniqueness: { scope: :attendance_session_id }
end
