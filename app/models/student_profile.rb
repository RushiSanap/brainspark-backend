class StudentProfile < ApplicationRecord
  belongs_to :user
  belongs_to :batch, optional: true
  has_many :batch_enrollments, dependent: :destroy

  validates :extra_time_percent, numericality: { in: 0..200 }
  validates :roll_number, uniqueness: { scope: :batch_id }, allow_blank: true

  delegate :name, :username, :email, to: :user, prefix: false, allow_nil: true

  def location
    batch&.course&.location
  end

  def grade
    batch&.course&.grade
  end
end
