class TargetExam < ApplicationRecord
  has_many :question_target_exams, dependent: :destroy
  has_many :questions, through: :question_target_exams

  validates :name, presence: true, uniqueness: { case_sensitive: false }

  scope :active, -> { where(active: true) }
  default_scope { order(:position, :name) }
end
