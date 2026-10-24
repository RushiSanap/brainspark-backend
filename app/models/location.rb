class Location < ApplicationRecord
  has_many :courses, dependent: :restrict_with_error
  has_many :batches, through: :courses
  # the classes the location offers; a class that has been set up there is a Course (see class_grade_ids)
  has_many :location_grades, dependent: :destroy
  has_many :grades, through: :location_grades

  validates :name, presence: true, uniqueness: { case_sensitive: false }

  scope :active, -> { where(active: true) }
end
