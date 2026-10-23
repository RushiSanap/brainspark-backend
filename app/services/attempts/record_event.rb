module Attempts
  # Integrity events from the browser (fullscreen exit, tab switch, copy attempts ...).
  # fullscreen_exit (only when the exam requires fullscreen) and tab_switch count as violations. When the exam auto-submits
  # on violations and the limit is reached, the attempt is finalised with reason 'violations'.
  class RecordEvent < BaseService
    KINDS = %w[fullscreen_exit fullscreen_enter tab_switch window_blur copy_attempt paste_attempt context_menu print_attempt
               network_offline network_online devtools_open].freeze
    COUNTED = %w[fullscreen_exit tab_switch].freeze

    Outcome = Struct.new(:recorded, :counted, :violation_count, :limit, :auto_submitted, :attempt, keyword_init: true)

    def initialize(attempt:, kind:, data: {}, ip: nil, user_agent: nil, now: Time.current) # rubocop:disable Lint/MissingSuper, Metrics/ParameterLists
      @attempt = attempt
      @kind = kind.to_s
      @data = data.respond_to?(:to_unsafe_h) ? data.to_unsafe_h : (data || {}).to_h
      @ip = ip
      @user_agent = user_agent
      @now = now
    end

    def call
      raise UnprocessableError, "kind must be one of #{KINDS.join(', ')}" unless KINDS.include?(@kind)

      Refresh.call(attempt: @attempt, now: @now, ip: @ip, user_agent: @user_agent)
      return outcome(false, false) unless @attempt.in_progress?

      counted = false
      @attempt.with_lock do
        next unless @attempt.in_progress?

        counted = counts?
        @attempt.events.create!(kind: @kind, data: sanitized_data, ip_address: @ip, user_agent: @user_agent)
        @attempt.update!(violation_count: @attempt.violation_count + 1, last_heartbeat_at: @now) if counted
      end
      auto = limit_reached?(counted)
      finalize_for_violations if auto
      outcome(true, counted, auto: auto)
    end

    private

    def exam = @attempt.exam

    # Browser-supplied details are kept small: at most 20 keys, scalar values, text cut to 200 characters.
    def sanitized_data
      @data.first(20).to_h do |key, value|
        [key.to_s.first(50), value.is_a?(Numeric) || [true, false].include?(value) ? value : value.to_s.first(200)]
      end
    end

    def counts?
      return false unless COUNTED.include?(@kind)

      @kind != 'fullscreen_exit' || exam.fullscreen_required
    end

    def limit_reached?(counted)
      limit = exam.tab_switch_limit
      counted && exam.auto_submit_on_violations && !limit.nil? && @attempt.violation_count >= limit
    end

    def finalize_for_violations
      Finalizer.call(attempt: @attempt, reason: 'violations', ip: @ip, user_agent: @user_agent, now: @now)
    end

    def outcome(recorded, counted, auto: false)
      Outcome.new(recorded: recorded, counted: counted, violation_count: @attempt.violation_count, limit: exam.tab_switch_limit,
                  auto_submitted: auto, attempt: @attempt)
    end
  end
end
