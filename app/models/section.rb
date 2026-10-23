# A section of a subject in one class (Mechanics, Physics, Class 11). Chapters and topics hang below it.
class Section < ApplicationRecord
  belongs_to :subject
  belongs_to :grade
  has_many :chapters, -> { order(:position, :id) }, dependent: :restrict_with_error
  has_many :questions, dependent: :restrict_with_error

  validates :name, presence: true, uniqueness: { scope: %i[subject_id grade_id] }
  validate :class_taught

  scope :active, -> { where(archived_at: nil) }

  def archived? = archived_at.present?

  private

  def class_taught
    return if subject.nil? || grade.nil? || SubjectGrade.exists?(subject_id: subject_id, grade_id: grade_id)

    errors.add(:grade, "is not linked to #{subject.name}. Link the class to the subject first")
  end
end
