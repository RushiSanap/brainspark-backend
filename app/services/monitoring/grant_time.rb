module Monitoring
  # Compensatory time for one student.
  #   * open attempt  -> Attempts::Clock#grant_time! (capped at the hard end unless allow_past_hard_end)
  #   * not started   -> ExamStudent#compensatory_minutes grows; the student's attempt will start with the extra time
  #   * finished      -> 409 (use a retest instead)
  class GrantTime < BaseService
    MAX_MINUTES = 600
    Outcome = Struct.new(:mode, :minutes, :applied_seconds, :capped, :attempt, :exam_student, keyword_init: true)

    def initialize(exam:, student_id:, minutes:, allow_past_hard_end: false)
      super()
      @exam = exam
      @student_id = student_id
      @minutes = Integer(minutes.to_s, 10)
      @allow_past_hard_end = ActiveModel::Type::Boolean.new.cast(allow_past_hard_end) || false
      raise UnprocessableError, "minutes must be between 1 and #{MAX_MINUTES}" unless @minutes.between?(1, MAX_MINUTES)
    rescue ArgumentError, TypeError
      raise UnprocessableError, 'minutes must be a whole number'
    end

    def call
      roster = LatestAttempt.roster_entry!(@exam, @student_id)
      attempt = LatestAttempt.for(@exam, @student_id)
      raise ConflictError, 'This student has already submitted. Give them a retest instead.' if attempt&.finished?

      attempt ? grant_to_attempt(attempt, roster) : grant_to_roster(roster)
    end

    private

    def grant_to_attempt(attempt, roster)
      before_seconds = attempt.extra_seconds
      events_before = attempt.events.where(kind: 'time_granted').count
      Attempts::Clock.new(attempt).grant_time!(minutes: @minutes, allow_past_hard_end: @allow_past_hard_end)
      attempt.reload
      applied = attempt.extra_seconds - before_seconds
      LatestAttempt.ensure_event!(attempt, 'time_granted', events_before,
                                  { requested_seconds: @minutes * 60, applied_seconds: applied, allow_past_hard_end: @allow_past_hard_end })
      Outcome.new(mode: 'attempt', minutes: @minutes, applied_seconds: applied, capped: applied < @minutes * 60,
                  attempt: attempt, exam_student: roster)
    end

    def grant_to_roster(roster)
      roster.update!(compensatory_minutes: roster.compensatory_minutes + @minutes,
                     allow_past_hard_end: roster.allow_past_hard_end || @allow_past_hard_end)
      Outcome.new(mode: 'roster', minutes: @minutes, applied_seconds: @minutes * 60, capped: false, attempt: nil, exam_student: roster)
    end
  end
end
