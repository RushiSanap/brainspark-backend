module Analytics
  # One student's accuracy in one subject, section, chapter or topic, exam by exam (each exam's counted attempt), in date order.
  # node_id 0 is the untagged questions of that level.
  class StudentNodeProgress < BaseService
    COLUMNS = { 'subject' => 'q.subject_id', 'section' => 'q.section_id', 'chapter' => 'q.chapter_id', 'topic' => 'q.topic_id' }.freeze

    def initialize(access:, student:, level:, node_id:)
      super()
      @access = access
      @student = student
      @column = COLUMNS.fetch(level) { raise UnprocessableError, 'level must be subject, section, chapter or topic' }
      @node_id = node_id.to_i
    end

    def call
      Result.connection.select_all(sql).map do |r|
        attempted = r['attempted'].to_i
        correct = r['correct'].to_i
        { exam_id: r['exam_id'].to_i, title: r['title'], date: r['exam_date']&.in_time_zone&.iso8601,
          attempted: attempted, correct: correct, accuracy: (correct * 100.0 / attempted).round(2) }
      end
    end

    private

    def sql
      attempts = CountedAttempts.subquery(exam_ids: @access.exam_scope.select(:id), student_id: @student.id).to_sql
      node = @node_id.zero? ? "#{@column} IS NULL" : "#{@column} = #{@node_id}"
      <<~SQL.squish
        SELECT e.id AS exam_id, e.title, e.window_start_at AS exam_date,
               COUNT(*) FILTER (WHERE rsp.outcome IN ('correct','wrong','partial')) AS attempted,
               COUNT(*) FILTER (WHERE rsp.outcome = 'correct') AS correct
        FROM responses rsp
        JOIN exam_questions eq ON eq.id = rsp.exam_question_id
        JOIN exams e ON e.id = eq.exam_id
        JOIN questions q ON q.id = eq.question_id
        WHERE rsp.attempt_id IN (#{attempts})
          AND #{node}
        GROUP BY e.id, e.title, e.window_start_at, e.created_at
        HAVING COUNT(*) FILTER (WHERE rsp.outcome IN ('correct','wrong','partial')) > 0
        ORDER BY COALESCE(e.window_start_at, e.created_at), e.id
      SQL
    end
  end
end
