class ExamPart < ApplicationRecord
  belongs_to :exam, inverse_of: :parts
  belongs_to :subject, optional: true
  has_many :exam_questions, -> { order(:position, :id) }, dependent: :destroy
  has_many :selection_rules, dependent: :destroy

  validates :name, presence: true

  # Part-wise timing runs the parts in order. A part that shares its timer with the part above joins that part's block, and a
  # block runs on its first part's duration. Returns the blocks, each an array of parts in order.
  def self.timing_blocks(parts)
    parts.to_a.each_with_object([]) do |part, blocks|
      part.shares_timer && blocks.any? ? blocks.last << part : blocks << [part]
    end
  end
end
