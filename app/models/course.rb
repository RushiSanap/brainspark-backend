# A class at a location (Class 9 at Dodi). It decides its own shape:
#   has_batches      - false for classes where everyone studies the same subjects; the class then owns one hidden
#                      default batch so students, exams and reports work the same as everywhere else.
#   has_batch_types  - true when batches are split into types (Regular, Integrated, ...) listed in batch_types.
#   batch_names      - the batch names a class with batches offers (PCM, PCB, PCMB ...); Add batch picks one of them.
class Course < ApplicationRecord
  TYPE_FORMAT = /\A[a-z0-9_]+\z/

  belongs_to :location
  belongs_to :grade
  has_many :batches, dependent: :restrict_with_error
  has_many :course_subjects, dependent: :destroy
  has_many :teaching_assignments, dependent: :destroy
  has_many :subjects, through: :course_subjects

  before_validation :default_name
  after_save :offer_grade_at_location

  validates :name, presence: true
  validates :grade_id, uniqueness: { scope: :location_id, message: 'is already offered at this location' }
  validate :batch_settings_consistent
  validate :batch_names_valid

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

  # a class that exists is always one the location offers
  def offer_grade_at_location
    return unless saved_change_to_id? || saved_change_to_location_id? || saved_change_to_grade_id?

    LocationGrade.find_or_create_by!(location_id: location_id, grade_id: grade_id)
  end

  def default_name
    self.name = grade.name if name.blank? && grade
  end

  def batch_settings_consistent
    errors.add(:has_batch_types, 'needs batches: turn "has batches" on first') if has_batch_types && !has_batches
    errors.add(:batch_types, batch_types_problem) if batch_types_problem
  end

  def batch_names_valid
    problem = batch_names_problem
    errors.add(:batch_names, problem) if problem
  end

  def batch_names_problem
    return 'must be empty when the class has no batches' if !has_batches && batch_names.any?

    batch_names_shape_problem
  end

  def batch_names_shape_problem
    if batch_names.any? { |n| n.blank? || n.length > 60 } then 'must be 1 to 60 characters each'
    elsif batch_names.uniq(&:downcase).size != batch_names.size then 'must not repeat a name'
    end
  end

  def batch_types_problem
    bad = batch_types.grep_v(TYPE_FORMAT)
    if has_batch_types && batch_types.empty? then 'must list at least one type when batches are split into types'
    elsif !has_batch_types && batch_types.any? then 'must be empty when batches are not split into types'
    elsif bad.any? then "has invalid entries: #{bad.join(', ')}"
    end
  end
end
