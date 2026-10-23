class ExamQuestion < ApplicationRecord
  string_enum :source, %w[manual random]
  string_enum :dropped_mode, %w[none full_marks excluded]

  belongs_to :exam
  belongs_to :exam_part
  belongs_to :question
  belongs_to :question_version
  has_many :responses, dependent: :restrict_with_error
  has_many :objections, dependent: :destroy

  validates :question_id, uniqueness: { scope: :exam_id, message: 'is already in this exam' }

  # The effective answer key: an objection-driven override wins over the question version's key.
  def effective_key
    override = key_override.presence
    return question_version.answer_key unless override

    question_version.answer_key.merge(override.symbolize_keys)
  end

  def dropped?
    !dropped_mode_none?
  end
end
