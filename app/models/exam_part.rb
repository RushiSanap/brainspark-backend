class ExamPart < ApplicationRecord
  belongs_to :exam, inverse_of: :parts
  belongs_to :subject, optional: true
  has_many :exam_questions, -> { order(:position, :id) }, dependent: :destroy
  has_many :selection_rules, dependent: :destroy

  validates :name, presence: true
end
