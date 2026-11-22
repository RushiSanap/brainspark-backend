# One register: a batch's attendance for one date and session.
class AttendanceSession < ApplicationRecord
  PERIODS = %w[morning afternoon].freeze

  belongs_to :batch
  belongs_to :taken_by, class_name: 'User'
  has_many :records, class_name: 'AttendanceRecord', dependent: :destroy

  validates :date, presence: true
  validates :period, inclusion: { in: PERIODS }
end
