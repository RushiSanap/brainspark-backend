module Monitoring
  # Shared helpers for the single-student actions of the monitoring board.
  module LatestAttempt
    def self.for(exam, student_id)
      Attempt.where(exam_id: exam.id, student_id: student_id).order(attempt_number: :desc).first
    end

    def self.roster_entry!(exam, student_id)
      exam.exam_students.find_by!(student_id: student_id)
    end

    # The collaborators (Attempts::Clock, Attempts::Finalizer) log their own events. When one did not, record it here so
    # every staff action leaves an AttemptEvent.
    def self.ensure_event!(attempt, kind, before_count, data)
      return if attempt.events.where(kind: kind).count > before_count

      attempt.events.create!(kind: kind, data: data)
    end
  end
end
