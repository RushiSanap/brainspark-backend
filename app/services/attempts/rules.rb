module Attempts
  # Small policy object for what the student may do right now (submit rules etc).
  class Rules
    def initialize(attempt, clock = Clock.new(attempt))
      @attempt = attempt
      @clock = clock
      @exam = attempt.exam
    end

    def early_submit_allowed?
      case @exam.early_submit
      when 'allowed' then true
      when 'after_minutes' then @clock.elapsed_active_seconds >= after_minutes * 60
      else false
      end
    end

    # Submitting is possible when the attempt is running and the early-submit rule is satisfied.
    def can_submit_now?
      @attempt.in_progress? && !@clock.paused? && early_submit_allowed?
    end

    # For early_submit = after_minutes: when the Submit button unlocks (approximate when pauses follow).
    def submit_allowed_at
      return nil unless @exam.early_submit_after_minutes?

      @attempt.started_at + @attempt.total_paused_seconds + (after_minutes * 60)
    end

    def submit_blocked_message
      return nil if early_submit_allowed?
      return "You can submit only after #{after_minutes} minutes." if @exam.early_submit_after_minutes?

      'This exam cannot be submitted early. It will be submitted automatically when time ends.'
    end

    private

    def after_minutes = @exam.early_submit_after_minutes.to_i
  end
end
