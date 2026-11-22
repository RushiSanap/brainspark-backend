module Analytics
  # One student's answers across every exam in scope (each exam's counted attempt), grouped subject > section > chapter > topic.
  # The same shape as StudentExamTree, without a single exam.
  class StudentProgressTree < StudentExamTree
    def initialize(access:, student:)
      super(access: access, student: student, exam_id: nil)
    end

    def call
      rows = Result.connection.select_all(progress_sql).to_a
      attempted = rows.size
      correct = rows.count { |r| r['outcome'] == 'correct' }
      {
        levels: LEVELS,
        totals: { attempted: attempted, correct: correct, accuracy: pct(correct, attempted) },
        nodes: serialize(group(rows), 0)
      }
    end

    private

    def progress_sql
      tree_sql(CountedAttempts.subquery(exam_ids: @access.exam_scope.select(:id), student_id: @student.id).to_sql)
    end
  end
end
