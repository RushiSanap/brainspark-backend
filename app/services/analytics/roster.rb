module Analytics
  # Everyone assigned to an exam (exam_students) with their latest attempt (alias la), result (rs) and
  # batch/location (b, l), filtered by location/batch/batch_type and, for teachers, by their batches.
  # Aliases: u, sp, b, c, l, la, rs, exams.
  class Roster
    JOINS = <<~SQL.squish.freeze
      JOIN exams ON exams.id = exam_students.exam_id
      JOIN users u ON u.id = exam_students.student_id
      LEFT JOIN student_profiles sp ON sp.user_id = exam_students.student_id
      LEFT JOIN batches b ON b.id = sp.batch_id
      LEFT JOIN courses c ON c.id = b.course_id
      LEFT JOIN locations l ON l.id = c.location_id
      LEFT JOIN LATERAL (
        SELECT at.* FROM attempts at
        WHERE at.exam_id = exam_students.exam_id AND at.student_id = exam_students.student_id
        ORDER BY at.attempt_number DESC LIMIT 1
      ) la ON TRUE
      LEFT JOIN results rs ON rs.attempt_id = la.id
    SQL

    # The student's roster state, derived from the latest attempt.
    LIST_FILTERS = {
      'absent' => 'la.id IS NULL AND COALESCE(exam_students.hard_login_override_at, exams.hard_login_at) < :now',
      'not_started' => 'la.id IS NULL',
      'started' => 'la.id IS NOT NULL',
      'submitted' => "la.status = 'submitted'",
      'auto_submitted' => "la.status = 'auto_submitted'",
      'in_progress' => "la.status IN ('in_progress', 'paused')"
    }.freeze

    # Roster rows of every exam (used by attendance reports); callers add their own where clauses.
    def self.base
      ExamStudent.joins(JOINS)
    end

    def initialize(exam:, filters: Filters.new, batch_ids: nil)
      @exam = exam
      @filters = filters
      @batch_ids = batch_ids
    end

    def relation
      rel = ExamStudent.where(exam_id: @exam.id).joins(JOINS)
      rel = @filters.apply(rel)
      rel = rel.where(b: { id: @batch_ids }) unless @batch_ids.nil?
      rel
    end

    def list(name, now: Time.current)
      condition = LIST_FILTERS[name.to_s]
      raise UnprocessableError, "list must be one of #{LIST_FILTERS.keys.join(', ')}" unless condition

      condition.include?(':now') ? relation.where(condition, now: now) : relation.where(condition)
    end

    def counts(now: Time.current)
      sql = ExamStudent.sanitize_sql_array([<<~SQL.squish, { now: now }])
        COUNT(*) AS assigned,
        COUNT(la.id) AS started,
        COUNT(*) FILTER (WHERE la.status = 'submitted') AS submitted,
        COUNT(*) FILTER (WHERE la.status = 'auto_submitted') AS auto_submitted,
        COUNT(*) FILTER (WHERE la.status IN ('in_progress', 'paused')) AS in_progress,
        COUNT(*) FILTER (WHERE la.id IS NULL) AS not_started,
        COUNT(*) FILTER (WHERE la.id IS NULL AND COALESCE(exam_students.hard_login_override_at, exams.hard_login_at) < :now) AS absent
      SQL
      row = ExamStudent.connection.select_one(relation.unscope(:order).select(Arel.sql(sql)).to_sql)
      row.transform_values(&:to_i).symbolize_keys
    end
  end
end
