class Topic < ApplicationRecord
  belongs_to :chapter
  has_one :section, through: :chapter
  has_many :questions, dependent: :restrict_with_error

  validates :name, presence: true, uniqueness: { scope: :chapter_id }

  scope :active, -> { where(archived_at: nil) }

  def archived? = archived_at.present?
end
