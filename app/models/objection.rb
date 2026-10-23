class Objection < ApplicationRecord
  string_enum :status, %w[pending rejected key_changed multiple_accepted dropped]

  belongs_to :exam_question
  belongs_to :student, class_name: 'User'
  belongs_to :resolved_by, class_name: 'User', optional: true

  validates :reason, presence: true
end
