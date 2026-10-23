module Monitoring
  # Staff submits a student's open attempt (Attempts::Finalizer with reason 'forced'); evaluation follows as usual.
  class ForceSubmit < BaseService
    def initialize(exam:, student_id:)
      super()
      @exam = exam
      @student_id = student_id
    end

    def call
      LatestAttempt.roster_entry!(@exam, @student_id)
      attempt = LatestAttempt.for(@exam, @student_id)
      raise ConflictError, 'This student has no open attempt to submit.' unless attempt&.open?

      events_before = attempt.events.where(kind: 'force_submit').count
      Attempts::Finalizer.call(attempt: attempt, reason: 'forced')
      attempt.reload
      LatestAttempt.ensure_event!(attempt, 'force_submit', events_before, { reason: 'forced' })
      attempt
    end
  end
end
