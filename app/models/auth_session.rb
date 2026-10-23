class AuthSession < ApplicationRecord
  belongs_to :user

  TTL = { 'student' => 12.hours, 'teacher' => 10.hours, 'admin' => 8.hours }.freeze
  IDLE_TIMEOUT_STAFF = 2.hours

  scope :active, -> { where(revoked_at: nil).where('expires_at > ?', Time.current) }

  # Returns [session, plain_token]. Only a SHA-256 digest of the token is stored.
  def self.issue!(user, ip: nil, user_agent: nil)
    token = SecureRandom.urlsafe_base64(32)
    session = create!(user: user, token_digest: digest(token), ip_address: ip, user_agent: user_agent.to_s.first(255),
                      last_seen_at: Time.current, expires_at: TTL.fetch(user.role).from_now)
    [session, token]
  end

  def self.authenticate(token)
    return nil if token.blank?

    session = active.includes(:user).find_by(token_digest: digest(token))
    return nil unless session&.user&.active?
    return nil if session.idle_expired?

    session
  end

  def self.digest(token)
    Digest::SHA256.hexdigest(token)
  end

  def idle_expired?
    return false if user.student? # students are bound by exam timers, not idle time

    last_seen_at.present? && last_seen_at < IDLE_TIMEOUT_STAFF.ago
  end

  def touch_seen!(ip: nil)
    return if last_seen_at && last_seen_at > 30.seconds.ago

    update_columns(last_seen_at: Time.current, ip_address: ip || ip_address)
  end

  def revoke!(reason = 'logout')
    update!(revoked_at: Time.current, revoked_reason: reason) unless revoked_at
  end
end
