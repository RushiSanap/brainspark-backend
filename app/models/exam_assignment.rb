class ExamAssignment < ApplicationRecord
  TYPES = %w[Grade Batch User].freeze

  belongs_to :exam
  belongs_to :location, optional: true

  validates :assignable_type, inclusion: { in: TYPES }
  validates :assignable_id, presence: true

  def assignable
    assignable_type.constantize.find_by(id: assignable_id)
  end
end
