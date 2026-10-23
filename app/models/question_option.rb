class QuestionOption < ApplicationRecord
  belongs_to :question_version, inverse_of: :options
  has_one_attached :image

  validates :label, presence: true
end
