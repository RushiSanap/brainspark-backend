class Attempt < ApplicationRecord
  string_enum :status, %w[in_progress paused submitted auto_submitted]

  belongs_to :exam
  belongs_to :student, class_name: 'User'
  belongs_to :auth_session, optional: true
  has_many :responses, dependent: :destroy
  has_many :events, class_name: 'AttemptEvent', dependent: :destroy
  has_one :result, dependent: :destroy

  scope :open_attempts, -> { where(status: %w[in_progress paused]) }

  def finished?
    submitted? || auto_submitted?
  end

  def open?
    !finished?
  end
end
