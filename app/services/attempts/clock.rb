module Attempts
  # All attempt timing goes through here; client clocks are never trusted.
  #   clock = Attempts::Clock.new(attempt, now: Time.current)
  #   clock.remaining_seconds   -> Integer seconds left (0 when over; accounts for pause and the student's hard end)
  #   clock.expired?            -> true when the attempt has run out of time (see #expired? for the exact rule)
  #   clock.grant_time!(minutes:, allow_past_hard_end: false) -> adds compensatory time to a running attempt
  #
  # The clock is read-only except for #grant_time!. Pause bookkeeping is persisted by Attempts::Refresh / Pause / Resume,
  # but the clock already reports a lost heartbeat as "paused as of the last heartbeat" before anything is persisted.
  class Clock
    attr_reader :attempt, :now

    def initialize(attempt, now: Time.current)
      @attempt = attempt
      @now = now
    end

    delegate :exam, to: :attempt

    def exam_student
      return @exam_student if defined?(@exam_student)

      @exam_student = ExamStudent.find_by(exam_id: attempt.exam_id, student_id: attempt.student_id)
    end

    # The moment everyone (this student) is cut off, or nil when no hard end applies
    # (demo exams, or an explicit admin exception via ExamStudent#allow_past_hard_end).
    def hard_end_at
      return nil if exam.is_demo?
      return nil if exam_student&.allow_past_hard_end

      exam_student ? exam_student.hard_end_at : exam.hard_end_at
    end

    def hard_ended?
      hard = hard_end_at
      !hard.nil? && now >= hard
    end

    delegate :finished?, to: :attempt

    # True when the timer is stopped: persisted paused status, or a lost heartbeat in pause mode.
    def paused?
      !finished? && (attempt.paused? || heartbeat_lost?)
    end

    # Pause mode only: no heartbeat for heartbeat_timeout_seconds while pausing is still allowed.
    def heartbeat_lost?
      return false unless attempt.in_progress? && pausing_allowed?

      last = attempt.last_heartbeat_at || attempt.started_at
      (now - last) > exam.heartbeat_timeout_seconds
    end

    # Pausing needs timer_mode 'pause' and unspent max_pauses / max_paused_seconds. Once spent the timer behaves as continuous.
    def pausing_allowed?
      return false unless exam.timer_mode_pause?
      return false if exam.max_pauses && attempt.pause_count >= exam.max_pauses
      return false if exam.max_paused_seconds && attempt.total_paused_seconds >= exam.max_paused_seconds

      true
    end

    # The instant the timer stopped (only meaningful while #paused?).
    def paused_reference
      attempt.paused_at || attempt.last_heartbeat_at || attempt.started_at
    end

    def remaining_seconds
      return 0 if finished? || hard_ended?

      raw = paused? ? attempt.effective_end_at - paused_reference : attempt.effective_end_at - now
      hard = hard_end_at
      raw = [raw, hard - now].min if hard
      [raw.ceil, 0].max
    end

    # Finished attempts count as expired (nothing left to run). A running attempt is expired when its time is up;
    # a paused attempt only expires through the hard end.
    def expired?
      return true if finished? || hard_ended?

      !paused? && remaining_seconds.zero?
    end

    # 'hard_end' when the exam's hard end cut the attempt, otherwise 'timeout'.
    def expiry_reason
      hard = hard_end_at
      return 'timeout' unless hard
      return 'hard_end' if paused? || hard <= attempt.effective_end_at

      'timeout'
    end

    # When the attempt's time ran out (used to stamp submitted_at on automatic submission).
    def deadline_at
      hard = hard_end_at
      return hard if paused?

      [attempt.effective_end_at, hard].compact.min
    end

    # Seconds of exam time the student has actually used (wall time minus credited pauses).
    def elapsed_active_seconds
      ref = paused? ? paused_reference : now
      [(ref - attempt.started_at - attempt.total_paused_seconds).floor, 0].max
    end

    # Adds compensatory time. The new end is capped at the hard end unless allow_past_hard_end (an explicit admin
    # exception, which is also stored on the student's ExamStudent row so the sweeper keeps honouring it).
    def grant_time!(minutes:, allow_past_hard_end: false)
      seconds = (minutes.to_f * 60).round
      raise ArgumentError, 'minutes must be positive' unless seconds.positive?

      attempt.with_lock do
        next if attempt.finished?

        persist_hard_end_exception! if allow_past_hard_end
        apply_grant(seconds, allow_past_hard_end)
      end
      attempt
    end

    private

    def persist_hard_end_exception!
      roster = exam_student
      roster&.update!(allow_past_hard_end: true)
    end

    def apply_grant(seconds, allow_past_hard_end)
      current_end = attempt.effective_end_at
      target = current_end + seconds
      hard = allow_past_hard_end ? nil : hard_end_at
      new_end = hard ? target.clamp(..[hard, current_end].max) : target
      applied = (new_end - current_end).round
      attempt.update!(effective_end_at: new_end, extra_seconds: attempt.extra_seconds + applied)
      attempt.events.create!(kind: 'time_granted', data: { requested_seconds: seconds, applied_seconds: applied,
                                                           effective_end_at: new_end.iso8601, capped: applied < seconds })
    end
  end
end
