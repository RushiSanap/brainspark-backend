class QuestionGrade < ApplicationRecord
  belongs_to :question
  belongs_to :grade
end
