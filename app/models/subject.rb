class Subject < ApplicationRecord
  has_many :subject_grades, dependent: :destroy
  has_many :grades, through: :subject_grades
  has_many :sections, -> { order(:position, :id) }, dependent: :restrict_with_error
  has_many :questions, dependent: :restrict_with_error
  has_many :course_subjects, dependent: :destroy
  has_many :batch_subjects, dependent: :destroy
  has_many :teacher_subjects, dependent: :destroy
  has_many :teaching_assignments, dependent: :destroy

  validates :name, presence: true, uniqueness: { case_sensitive: false }

  scope :active, -> { where(archived_at: nil) }
  scope :taught_in, ->(grade_id) { where(id: SubjectGrade.where(grade_id: grade_id).select(:subject_id)) }
  default_scope { order(:position, :name) }

  def archived? = archived_at.present?
end
