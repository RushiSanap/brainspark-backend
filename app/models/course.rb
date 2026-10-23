# A class at a location (Class 9 at Dodi). It decides its own shape:
#   has_batches      - false for classes where everyone studies the same subjects; the class then owns one hidden
#                      default batch so students, exams and reports work the same as everywhere else.
#   has_batch_types  - true when batches are split into types (Regular, Integrated, ...) listed in batch_types.
class Course < ApplicationRecord
  TYPE_FORMAT = /\A[a-z0-9_]+\z/

  belongs_to :location
  belongs_to :grade
  has_many :batches, dependent: :restrict_with_error
  has_many :course_subjects, dependent: :destroy
  has_many :subjects, through: :course_subjects

  before_validation :default_name

  validates :name, presence: true
  validates :grade_id, uniqueness: { scope: :location_id, message: 'is already offered at this location' }
  validate :batch_settings_consistent

  scope :active, -> { where(active: true) }

  # Batches the admin manages (everything except the hidden default batch of a class without batches).
  def named_batches
    batches.where(default_batch: false)
  end

  def default_batch
    batches.find_by(default_batch: true)
  end

  # Types a batch of this class may have.
  def allowed_batch_types
    has_batch_types ? batch_types : ['standard']
  end

  def self.slug_type(value)
    value.to_s.strip.downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_+|_+\z/, '')
  end

  private

  def default_name
    self.name = grade.name if name.blank? && grade
  end

  def batch_settings_consistent
    errors.add(:has_batch_types, 'needs batches: turn "has batches" on first') if has_batch_types && !has_batches
    errors.add(:batch_types, batch_types_problem) if batch_types_problem
  end

  def batch_types_problem
    bad = batch_types.grep_v(TYPE_FORMAT)
    if has_batch_types && batch_types.empty? then 'must list at least one type when batches are split into types'
    elsif !has_batch_types && batch_types.any? then 'must be empty when batches are not split into types'
    elsif bad.any? then "has invalid entries: #{bad.join(', ')}"
    end
  end
end
