class Location < ApplicationRecord
  has_many :courses, dependent: :restrict_with_error
  has_many :batches, through: :courses
  # the classes the location offers; a class that has been set up there is a Course (see class_grade_ids)
  has_many :location_grades, dependent: :destroy
  has_many :grades, through: :location_grades

  CODE_PATTERN = /\AL[A-Z0-9]{5}\z/
  MAX_CODE_ATTEMPTS = 10

  before_validation :generate_code, on: :create, unless: :code

  validates :name, presence: true, uniqueness: { case_sensitive: false }
  validates :code, uniqueness: true, allow_nil: true

  scope :active, -> { where(active: true) }

  private

  # "L" + 5 random letters/digits (e.g. LQ7K2X), unique across locations, as Question#generate_code does for questions.
  def generate_code
    MAX_CODE_ATTEMPTS.times do
      candidate = "L#{SecureRandom.alphanumeric(5).upcase}"
      return self.code = candidate unless Location.exists?(code: candidate)
    end
    raise ActiveRecord::RecordNotSaved, "Could not generate a location code after #{MAX_CODE_ATTEMPTS} attempts"
  end
end
