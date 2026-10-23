module Attempts
  # Single source of truth for "may this student start (or resume) this exam right now?".
  # Used by the dashboard, the instructions page and Attempts::Start, so they can never disagree.
  class Eligibility
    Block = Struct.new(:code, :message)

    attr_reader :exam, :exam_student, :latest_attempt, :now

    def initialize(exam:, exam_student:, latest_attempt:, now: Time.current)
      @exam = exam
      @exam_student = exam_student
      @latest_attempt = latest_attempt
      @now = now
    end

    def open_attempt
      return @open_attempt if defined?(@open_attempt)

      @open_attempt = latest_attempt if latest_attempt&.open? && !Clock.new(latest_attempt, now: now).expired?
    end

    def can_resume? = !open_attempt.nil?

    def can_start? = block.nil?

    # nil when a new attempt may be created now, otherwise a Block(code, message).
    def block
      return @block if defined?(@block)

      @block = compute_block
    end

    def window_start_at = exam_student&.window_start_at || exam.window_start_at
    def hard_login_at = exam_student&.hard_login_at || exam.hard_login_at
    def hard_end_at = exam_student&.hard_end_at || exam.hard_end_at

    # The attempt_number a new attempt would get.
    def next_attempt_number
      return 1 unless latest_attempt
      return exam_student.retest_attempt_number if retest_pending?

      latest_attempt.attempt_number + 1
    end

    def retest_pending?
      exam_student&.retest_attempt_number.present? && latest_attempt&.finished? &&
        exam_student.retest_attempt_number > latest_attempt.attempt_number
    end

    # Seconds the student would get if they started at `at` (before the hard end cut).
    def full_seconds
      extra = exam_student ? ((base_seconds * extra_percent) / 100.0).round + (exam_student.compensatory_minutes * 60) : 0
      [base_seconds, extra]
    end

    def effective_end_if_started(at)
      base, extra = full_seconds
      finish = at + base + extra
      return finish if exam.is_demo? || exam_student&.allow_past_hard_end || hard_end_at.nil?

      [finish, hard_end_at].min
    end

    private

    def base_seconds = exam.duration_minutes * 60

    def extra_percent
      profile = exam_student&.student&.student_profile
      profile ? profile.extra_time_percent : 0
    end

    def compute_block
      return err('exam_cancelled', 'This exam has been cancelled.') if exam.cancelled?
      return err('exam_not_published', 'This exam is not available yet.') unless exam.published?
      return err('attempt_in_progress', 'You already have an attempt in progress. Resume it.') if can_resume?
      return demo_block if exam.is_demo?

      roster_block || timing_block
    end

    def demo_block = nil

    def roster_block
      return err('not_on_roster', 'You are not assigned to this exam.') unless exam_student
      return nil unless latest_attempt
      return nil if retest_pending?

      err('already_attempted', 'You have already taken this exam.')
    end

    def timing_block
      return err('exam_not_scheduled', 'This exam has not been scheduled yet.') unless window_start_at
      return err('not_started_yet', 'The exam has not started yet.') if now < window_start_at

      login_cutoff = hard_login_at || hard_end_at
      return err('login_closed', 'The time to start this exam is over.') if login_cutoff && now > login_cutoff
      return err('exam_ended', 'This exam has ended.') if effective_end_if_started(now) <= now

      nil
    end

    def err(code, message) = Block.new(code, message)
  end
end
