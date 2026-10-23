module Attempts
  # Attempts::Finalizer.call(attempt: Attempt, reason: 'student'|'timeout'|'hard_end'|'forced'|'violations')
  # Idempotent. Marks the attempt submitted (student) or auto_submitted (everything else), stamps submitted_at, logs an event
  # and enqueues evaluation (inline in the test environment). Demo exams are finalised but never evaluated.
  # Optional ip: / user_agent: / now: only enrich the logged event and the timestamps.
  class Finalizer < BaseService
    REASONS = %w[student timeout hard_end forced violations].freeze
    EVENT_KINDS = { 'student' => 'submit', 'forced' => 'force_submit' }.freeze

    def initialize(attempt:, reason:, ip: nil, user_agent: nil, now: Time.current) # rubocop:disable Lint/MissingSuper
      @attempt = attempt
      @reason = reason.to_s
      @ip = ip
      @user_agent = user_agent
      @now = now
      raise ArgumentError, "unknown reason #{@reason.inspect}" unless REASONS.include?(@reason)
    end

    def call
      return @attempt if @attempt.finished?

      finalized = false
      @attempt.with_lock do
        unless @attempt.finished?
          close_attempt
          finalized = true
        end
      end
      enqueue_evaluation if finalized
      @attempt
    end

    private

    def close_attempt
      clock = Clock.new(@attempt, now: @now)
      submitted_at = submitted_at_for(clock)
      updates = { status: @reason == 'student' ? 'submitted' : 'auto_submitted', submitted_at: submitted_at, submit_reason: @reason }
      close_open_pause(updates, submitted_at)
      @attempt.update!(updates)
      @attempt.events.create!(kind: EVENT_KINDS.fetch(@reason, 'auto_submit'), ip_address: @ip, user_agent: @user_agent,
                              data: { reason: @reason, violation_count: @attempt.violation_count })
    end

    def submitted_at_for(clock)
      stamp = %w[timeout hard_end].include?(@reason) ? [@now, clock.deadline_at].compact.min : @now
      [stamp, @attempt.started_at].max
    end

    # A pause still open at submission counts as paused time, so time_taken stays accurate.
    def close_open_pause(updates, submitted_at)
      return unless @attempt.paused_at

      updates[:total_paused_seconds] = @attempt.total_paused_seconds + [(submitted_at - @attempt.paused_at).round, 0].max
      updates[:paused_at] = nil
    end

    def enqueue_evaluation
      return if @attempt.exam.is_demo?

      attempt_id = @attempt.id
      ActiveRecord.after_all_transactions_commit do
        if Rails.env.test?
          EvaluateAttemptJob.perform_now(attempt_id)
        else
          EvaluateAttemptJob.perform_later(attempt_id)
        end
      end
    end
  end
end
