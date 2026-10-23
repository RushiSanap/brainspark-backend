# A school class, 1..12. Named Grade because `Class` is reserved in Ruby.
class Grade < ApplicationRecord
  has_many :courses, dependent: :restrict_with_error
  has_many :subject_grades, dependent: :destroy
  has_many :subjects, through: :subject_grades
  has_many :sections, dependent: :restrict_with_error

  validates :level, presence: true, uniqueness: true, inclusion: { in: 1..12 }
  validates :name, presence: true

  default_scope { order(:level) }
end
