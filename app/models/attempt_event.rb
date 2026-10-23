class AttemptEvent < ApplicationRecord
  belongs_to :attempt

  KINDS = %w[start answer pause resume heartbeat_lost violation fullscreen_exit tab_switch submit auto_submit
             force_submit time_granted session_replaced].freeze

  validates :kind, presence: true
  before_create { self.created_at ||= Time.current }
end
