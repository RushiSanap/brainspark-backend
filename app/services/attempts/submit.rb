module Attempts
  # Student-initiated submit. Idempotent: submitting a finished attempt just returns it.
  class Submit < BaseService
    def initialize(attempt:, ip: nil, user_agent: nil, now: Time.current) # rubocop:disable Lint/MissingSuper
      @attempt = attempt
      @ip = ip
      @user_agent = user_agent
      @now = now
    end

    def call
      Refresh.call(attempt: @attempt, now: @now, ip: @ip, user_agent: @user_agent)
      return @attempt if @attempt.finished?
      raise ExamRuleError.new('The timer is paused. Press Resume first.', code: 'attempt_paused') if @attempt.paused?

      rules = Rules.new(@attempt, Clock.new(@attempt, now: @now))
      raise ExamRuleError.new(rules.submit_blocked_message, code: 'early_submit_not_allowed') unless rules.early_submit_allowed?

      Finalizer.call(attempt: @attempt, reason: 'student', ip: @ip, user_agent: @user_agent, now: @now)
    end
  end
end
