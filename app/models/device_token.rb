# A push token for one phone or browser. A token belongs to one account at a time: when a shared phone signs in as
# someone else, the controller moves the token over.
class DeviceToken < ApplicationRecord
  PLATFORMS = %w[android web].freeze

  belongs_to :user

  validates :token, presence: true, length: { maximum: 4096 }, uniqueness: true
  validates :platform, inclusion: { in: PLATFORMS }
end
