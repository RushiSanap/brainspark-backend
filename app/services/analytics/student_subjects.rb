module Analytics
  # One student's answers across every exam they took (each exam's counted attempt), grouped by subject.
  # Untagged questions go under "Untagged" (id nil).
  class StudentSubjects < BaseService
    def initialize(access:, student:)
      super()
      @access = access
      @student = student
    end

    def call
      subjects = Result.connection.select_all(sql).map { |r| subject_row(r) }
      attempted = subjects.sum { |s| s[:attempted] }
      correct = subjects.sum { |s| s[:correct] }
      totals = { attempted: attempted, correct: correct, accuracy: rate(correct, attempted) }
      { subjects: subjects.sort_by { |s| s[:name].downcase }, totals: totals }
    end

    private

    def subject_row(row)
      attempted = row['attempted'].to_i
      correct = row['correct'].to_i
      { id: row['subject_id']&.to_i, name: row['subject_name'] || 'Untagged', attempted: attempted, correct: correct,
        wrong: attempted - correct, accuracy: rate(correct, attempted) }
    end

    def rate(correct, attempted)
      attempted.zero? ? nil : (correct * 100.0 / attempted).round(2)
    end

    def sql
      exam_ids = @access.exam_scope.select(:id)
      attempts = CountedAttempts.subquery(exam_ids: nil, student_id: @student.id).where(exam_id: exam_ids).to_sql
      <<~SQL.squish
        SELECT q.subject_id, sub.name AS subject_name,
               COUNT(*) FILTER (WHERE rsp.outcome IN ('correct','wrong','partial')) AS attempted,
               COUNT(*) FILTER (WHERE rsp.outcome = 'correct') AS correct
        FROM responses rsp
        JOIN exam_questions eq ON eq.id = rsp.exam_question_id
        JOIN questions q ON q.id = eq.question_id
        LEFT JOIN subjects sub ON sub.id = q.subject_id
        WHERE rsp.attempt_id IN (#{attempts})
        GROUP BY q.subject_id, sub.name
        HAVING COUNT(*) FILTER (WHERE rsp.outcome IN ('correct','wrong','partial')) > 0
      SQL
    end
  end
end
