class Chapter < ApplicationRecord
  belongs_to :section
  has_one :subject, through: :section
  has_many :topics, -> { order(:position, :id) }, dependent: :restrict_with_error
  has_many :questions, dependent: :restrict_with_error
  has_one :grade, through: :section

  validates :name, presence: true, uniqueness: { scope: :section_id }

  scope :active, -> { where(archived_at: nil) }

  def archived? = archived_at.present?
end
