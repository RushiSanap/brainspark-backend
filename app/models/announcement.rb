class Announcement < ApplicationRecord
  belongs_to :author, class_name: 'User'

  validates :title, :body, presence: true

  scope :current, -> { where('published_at <= ?', Time.current).where('expires_at IS NULL OR expires_at > ?', Time.current) }
end
