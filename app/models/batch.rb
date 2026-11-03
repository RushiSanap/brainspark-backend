class Batch < ApplicationRecord
  belongs_to :course
  has_one :location, through: :course
  has_one :grade, through: :course
  has_many :batch_subjects, dependent: :destroy
  has_many :subjects, through: :batch_subjects
  has_many :student_profiles, dependent: :restrict_with_error
  has_many :students, through: :student_profiles, source: :user
  has_many :batch_enrollments, dependent: :restrict_with_error
  has_many :teaching_assignments, dependent: :destroy

  validates :name, :academic_year, presence: true
  validates :batch_type, format: { with: Course::TYPE_FORMAT }
  validate :type_allowed_by_class
  validate :class_has_batches

  scope :active, -> { where(active: true) }
  scope :named, -> { where(default_batch: false) }

  # e.g. 2026-27 (the year starts in April).
  def self.current_academic_year(today = Time.zone.today)
    start = today.month >= 4 ? today.year : today.year - 1
    "#{start}-#{format('%02d', (start + 1) % 100)}"
  end

  def display_name
    return "#{course.location.name} · #{course.grade.name}" if default_batch

    type = batch_type == 'standard' ? '' : " (#{batch_type.humanize})"
    "#{course.location.name} · #{course.grade.name} · #{name}#{type}"
  end

  private

  def type_allowed_by_class
    return if course.nil? || course.allowed_batch_types.include?(batch_type)

    errors.add(:batch_type, type_error)
  end

  def type_error
    return 'is not used by this class: turn on batch types in the class settings first' unless course.has_batch_types

    types = course.batch_types.map(&:humanize).to_sentence(two_words_connector: ' or ', last_word_connector: ', or ')
    "must be one of #{types} for this class"
  end

  def class_has_batches
    return if course.nil? || default_batch || course.has_batches

    errors.add(:course, 'has no batches: its subjects and students belong to the class itself')
  end
end
