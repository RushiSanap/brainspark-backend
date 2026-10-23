# A subject taught in a class (Physics in Class 11).
class SubjectGrade < ApplicationRecord
  belongs_to :subject
  belongs_to :grade

  validates :grade_id, uniqueness: { scope: :subject_id }
end
