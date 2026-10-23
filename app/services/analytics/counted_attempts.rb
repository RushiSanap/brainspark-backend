module Analytics
  # The attempt that counts for a student in an exam: their latest finished attempt that has a result
  # (so a retest replaces the earlier attempt in every statistic).
  module CountedAttempts
    FINISHED = %w[submitted auto_submitted].freeze

    # Sub-select of attempt ids for `attempt_id IN (...)`.
    def self.subquery(exam_ids: nil, student_id: nil)
      rel = Attempt.joins(:result).where(status: FINISHED)
      rel = rel.where(exam_id: exam_ids) if exam_ids
      rel = rel.where(student_id: student_id) if student_id
      rel.select('DISTINCT ON (attempts.exam_id, attempts.student_id) attempts.id')
         .order('attempts.exam_id, attempts.student_id, attempts.attempt_number DESC')
    end
  end
end
