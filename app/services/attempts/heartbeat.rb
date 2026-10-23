module Attempts
  # Records that the student's browser is alive. A heartbeat never resumes a paused attempt.
  class Heartbeat < BaseService
    def initialize(attempt:, now: Time.current, ip: nil, user_agent: nil) # rubocop:disable Lint/MissingSuper
      @attempt = attempt
      @now = now
      @ip = ip
      @user_agent = user_agent
    end

    def call
      Refresh.call(attempt: @attempt, now: @now, ip: @ip, user_agent: @user_agent)
      self.class.touch(@attempt, @now) # rubocop:disable Rails/SkipsModelValidations
      @attempt
    end

    # Cheap write used by every attempt request to keep last_heartbeat_at fresh.
    def self.touch(attempt, now)
      return unless attempt.in_progress?
      return if attempt.last_heartbeat_at && attempt.last_heartbeat_at > now - 1

      attempt.update_columns(last_heartbeat_at: now, updated_at: now) # rubocop:disable Rails/SkipsModelValidations
    end
  end
end
