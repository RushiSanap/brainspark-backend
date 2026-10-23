module Monitoring
  # Lets a student whose attempt is stuck (lost device, "session replaced" loop, stuck pause) get back in:
  #   1. every active login session of the student is revoked (reason 'admin_reentry'), so they sign in afresh
  #   2. the attempt is detached from the dead session (auth_session_id = nil)
  #   3. a paused attempt is resumed through Attempts::Resume (credits the pause like a normal resume)
  class AllowReentry < BaseService
    Outcome = Struct.new(:attempt, :revoked_sessions, :resumed, keyword_init: true)

    def initialize(exam:, student_id:)
      super()
      @exam = exam
      @student_id = student_id
    end

    def call
      LatestAttempt.roster_entry!(@exam, @student_id)
      attempt = LatestAttempt.for(@exam, @student_id)
      raise ConflictError, 'This student has no open attempt to re-enter.' unless attempt&.open?

      revoked = revoke_sessions
      attempt.update!(auth_session_id: nil)
      resumed = attempt.paused? && Attempts::Resume.call(attempt: attempt).resumed
      attempt.reload
      attempt.events.create!(kind: 'session_replaced',
                             data: { by: 'staff_reentry', revoked_sessions: revoked,
                                     resumed_pause: resumed ? true : false })
      Outcome.new(attempt: attempt, revoked_sessions: revoked, resumed: resumed ? true : false)
    end

    private

    def revoke_sessions
      sessions = AuthSession.active.where(user_id: @student_id).to_a
      sessions.each { |s| s.revoke!('admin_reentry') }
      sessions.size
    end
  end
end
