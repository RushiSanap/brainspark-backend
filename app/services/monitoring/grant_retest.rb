module Monitoring
  # Gives one student a fresh window (and, when they already have an attempt, one more attempt).
  #
  # Stored on the student's ExamStudent row:
  #   window_start_override_at / hard_login_override_at / hard_end_override_at  the new window
  #   retest_attempt_number   = latest attempt_number + 1 (nil when the student never started)
  #   retest_allowed_from     = when staff granted it
  #
  # The student engine (Attempts::Eligibility) treats a finished latest attempt plus
  # retest_attempt_number > latest.attempt_number as "a new attempt may start" and Attempts::Start clears the number once
  # the retest attempt is created. Statistics count the latest finished attempt of each student.
  class GrantRetest < BaseService
    Outcome = Struct.new(:exam_student, :attempt_number, :mode, keyword_init: true)

    def initialize(exam:, student_id:, window_start_at:, hard_login_at:, hard_end_at:, now: Time.current) # rubocop:disable Metrics/ParameterLists
      super()
      @exam = exam
      @student_id = student_id
      @window_start_at = parse(:window_start_at, window_start_at)
      @hard_login_at = parse(:hard_login_at, hard_login_at)
      @hard_end_at = parse(:hard_end_at, hard_end_at)
      @now = now
      validate_window!
    end

    def call
      roster = LatestAttempt.roster_entry!(@exam, @student_id)
      latest = LatestAttempt.for(@exam, @student_id)
      raise ConflictError, 'This student has an attempt in progress. Force-submit it before granting a retest.' if latest&.open?

      number = latest && (latest.attempt_number + 1)
      roster.update!(window_start_override_at: @window_start_at, hard_login_override_at: @hard_login_at,
                     hard_end_override_at: @hard_end_at, retest_attempt_number: number, retest_allowed_from: @now)
      student = roster.student
      Notifications::Broadcast.call(users: [student], kind: 'exam_retest', title: "Retest scheduled: #{@exam.title}",
                                    body: "You can take this exam again from #{@window_start_at.in_time_zone.strftime('%d %b %Y, %H:%M')}.",
                                    data: { exam_id: @exam.id }, email: true)
      Outcome.new(exam_student: roster, attempt_number: number, mode: latest ? 'retest' : 'new_window')
    end

    private

    def parse(field, value)
      raise UnprocessableError, "#{field} is required" if value.blank?

      Time.zone.iso8601(value.to_s)
    rescue ArgumentError
      raise UnprocessableError, "#{field} must be an ISO-8601 time"
    end

    def validate_window!
      errors = []
      errors << 'hard_login_at must be after window_start_at' unless @hard_login_at > @window_start_at
      errors << 'hard_end_at must not be before hard_login_at' if @hard_end_at < @hard_login_at
      if @hard_end_at < @window_start_at + @exam.duration_minutes.minutes
        errors << 'hard_end_at must allow the full duration after window_start_at'
      end
      raise UnprocessableError, errors if errors.any?
    end
  end
end
