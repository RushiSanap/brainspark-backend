module Attempts
  # Pauses the timer (pause mode only). reason:
  #   'heartbeat_lost' -> paused as of the LAST heartbeat (nothing was heard since)
  #   'explicit'       -> paused now (student closed the window / pressed pause; also sent via sendBeacon)
  # No-op (returns the attempt untouched) in continuous mode, once max_pauses / max_paused_seconds are spent, or when not running.
  class Pause < BaseService
    def initialize(attempt:, reason: 'explicit', now: Time.current, ip: nil, user_agent: nil) # rubocop:disable Lint/MissingSuper
      @attempt = attempt
      @reason = reason
      @now = now
      @ip = ip
      @user_agent = user_agent
    end

    def call
      @attempt.with_lock do
        clock = Clock.new(@attempt, now: @now)
        next unless @attempt.in_progress? && clock.pausing_allowed?
        next if @reason == 'heartbeat_lost' && !clock.heartbeat_lost?

        pause!
      end
      @attempt
    end

    private

    def pause!
      at = paused_at
      @attempt.update!(status: 'paused', paused_at: at, pause_count: @attempt.pause_count + 1)
      data = { reason: @reason, paused_at: at.iso8601 }
      @attempt.events.create!(kind: 'heartbeat_lost', data: data, ip_address: @ip, user_agent: @user_agent) if @reason == 'heartbeat_lost'
      @attempt.events.create!(kind: 'pause', data: data, ip_address: @ip, user_agent: @user_agent)
    end

    def paused_at
      return @now unless @reason == 'heartbeat_lost'

      [@attempt.last_heartbeat_at || @attempt.started_at, @attempt.started_at].max
    end
  end
end
