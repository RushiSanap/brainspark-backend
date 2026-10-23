class Location < ApplicationRecord
  has_many :courses, dependent: :restrict_with_error
  has_many :batches, through: :courses
  has_many :grades, through: :courses

  validates :name, presence: true, uniqueness: { case_sensitive: false }

  scope :active, -> { where(active: true) }
end
