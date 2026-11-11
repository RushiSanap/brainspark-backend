# A class (grade) an exam is for.
class ExamGrade < ApplicationRecord
  belongs_to :exam
  belongs_to :grade
end
