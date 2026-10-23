module Attempts
  # Restarts the clock of a paused attempt. effective_end_at moves out by the paused duration, limited by the remaining
  # max_paused_seconds allowance and by the hard end (unless the student has an allow_past_hard_end exception).
  # Returns a Result with the attempt and what happened, so the client can warn when time was cut.
  class Resume < BaseService
    Result = Struct.new(:attempt, :resumed, :paused_seconds, :credited_seconds, :time_cut_seconds, keyword_init: true)

    def initialize(attempt:, now: Time.current, ip: nil, user_agent: nil, auth_session: nil) # rubocop:disable Lint/MissingSuper
      @attempt = attempt
      @now = now
      @ip = ip
      @user_agent = user_agent
      @auth_session = auth_session
    end

    def call
      Refresh.call(attempt: @attempt, now: @now, ip: @ip, user_agent: @user_agent)
      return result(false) unless @attempt.paused?

      outcome = nil
      @attempt.with_lock do
        outcome = @attempt.paused? ? resume! : result(false)
      end
      outcome
    end

    private

    def resume!
      clock = Clock.new(@attempt, now: @now)
      paused_for = [(@now - @attempt.paused_at).round, 0].max
      credit = [paused_for, allowance].min
      new_end = @attempt.effective_end_at + credit
      hard = clock.hard_end_at
      new_end = [new_end, hard].min if hard && new_end > hard
      new_end = [new_end, @attempt.effective_end_at].max
      applied = (new_end - @attempt.effective_end_at).round
      @attempt.update!(status: 'in_progress', paused_at: nil, effective_end_at: new_end, last_heartbeat_at: @now,
                       total_paused_seconds: @attempt.total_paused_seconds + credit,
                       auth_session_id: @auth_session&.id || @attempt.auth_session_id)
      cut = credit - applied
      @attempt.events.create!(kind: 'resume', ip_address: @ip, user_agent: @user_agent,
                              data: { paused_seconds: paused_for, credited_seconds: credit, time_cut_seconds: cut,
                                      effective_end_at: new_end.iso8601 })
      result(true, paused_for, credit, cut)
    end

    def allowance
      max = @attempt.exam.max_paused_seconds
      max ? [max - @attempt.total_paused_seconds, 0].max : Float::INFINITY
    end

    def result(resumed, paused = 0, credited = 0, cut = 0)
      Result.new(attempt: @attempt, resumed: resumed, paused_seconds: paused, credited_seconds: credited, time_cut_seconds: cut)
    end
  end
end
