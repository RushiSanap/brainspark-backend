class ExamStudent < ApplicationRecord
  belongs_to :exam
  belongs_to :student, class_name: 'User'

  validates :compensatory_minutes, numericality: { greater_than_or_equal_to: 0 }

  def window_start_at = window_start_override_at || exam.window_start_at
  def hard_login_at = hard_login_override_at || exam.hard_login_at
  def hard_end_at = hard_end_override_at || exam.hard_end_at
end
