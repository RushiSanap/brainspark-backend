class QuestionTargetExam < ApplicationRecord
  belongs_to :question
  belongs_to :target_exam
end
