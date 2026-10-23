module Attempts
  # Lazy state resolution, called by every request that touches an attempt (and by the sweeper), so correctness never
  # depends on a background worker:
  #   1. pause mode + lost heartbeat -> persist the pause as of the last heartbeat
  #   2. time up / hard end          -> finalize (timeout | hard_end)
  # Returns the (reloaded when changed) attempt.
  class Refresh < BaseService
    def initialize(attempt:, now: Time.current, ip: nil, user_agent: nil) # rubocop:disable Lint/MissingSuper
      @attempt = attempt
      @now = now
      @ip = ip
      @user_agent = user_agent
    end

    def call
      return @attempt if @attempt.finished?

      clock = Clock.new(@attempt, now: @now)
      pause_for_lost_heartbeat if clock.heartbeat_lost?
      clock = Clock.new(@attempt, now: @now)
      finalize_if_expired(clock)
      @attempt
    end

    private

    def pause_for_lost_heartbeat
      Pause.call(attempt: @attempt, now: @now, reason: 'heartbeat_lost', ip: @ip, user_agent: @user_agent)
    end

    def finalize_if_expired(clock)
      return unless clock.expired?

      Finalizer.call(attempt: @attempt, reason: clock.expiry_reason, now: @now, ip: @ip, user_agent: @user_agent)
    end
  end
end
