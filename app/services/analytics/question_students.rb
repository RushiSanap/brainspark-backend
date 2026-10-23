module Analytics
  # Students who faced one exam question: what they chose, the outcome, marks and time spent.
  # Rows carry student_name, student_username, roll_number, batch_name, location_name, selected_options, numeric_value,
  # outcome, marks_awarded, time_spent_seconds, response_status (read them with AnalyticsDrilldownRowSerializer).
  class QuestionStudents
    OUTCOME_SQL = "COALESCE(rsp.outcome, 'unattempted')".freeze
    ATTEMPTED = %w[correct wrong partial].freeze
    OUTCOMES = %w[correct wrong partial unattempted dropped].freeze
    SORTS = {
      'name' => 'u.name %<dir>s', 'time' => 'COALESCE(rsp.time_spent_seconds, 0) %<dir>s',
      'marks' => 'rsp.marks_awarded %<dir>s NULLS LAST', 'outcome' => "#{OUTCOME_SQL} %<dir>s"
    }.freeze
    SELECT = <<~SQL.squish.freeze
      results.id, results.student_id, results.attempt_id, u.name AS student_name, u.username AS student_username,
      sp.roll_number AS roll_number, b.id AS eff_batch_id, b.name AS batch_name, l.name AS location_name,
      rsp.selected_options AS selected_options, rsp.numeric_value AS numeric_value, #{OUTCOME_SQL} AS outcome,
      rsp.marks_awarded AS marks_awarded, COALESCE(rsp.time_spent_seconds, 0) AS time_spent_seconds, rsp.status AS response_status
    SQL

    # outcome: attempted (default) | all | skipped | correct | wrong | partial | unattempted | dropped
    def initialize(exam:, exam_question:, filters: Filters.new, batch_ids: nil, outcome: nil, sort: nil, dir: nil) # rubocop:disable Metrics/ParameterLists
      @exam = exam
      @exam_question = exam_question
      @filters = filters
      @batch_ids = batch_ids
      @outcome = outcome.presence || 'attempted'
      @sort = SORTS.key?(sort.to_s) ? sort.to_s : 'name'
      @dir = dir.to_s.casecmp?('desc') ? 'DESC' : 'ASC'
      @outcome = 'unattempted' if @outcome == 'skipped'
      return if %w[attempted all].include?(@outcome) || OUTCOMES.include?(@outcome)

      raise UnprocessableError, "outcome must be one of attempted, all, skipped, #{OUTCOMES.join(', ')}"
    end

    def relation
      join = Result.sanitize_sql_array(['LEFT JOIN responses rsp ON rsp.attempt_id = results.attempt_id AND rsp.exam_question_id = ?',
                                        @exam_question.id])
      rel = ResultScope.new(exam_ids: @exam.id, filters: @filters, batch_ids: @batch_ids).relation.joins(join).select(Arel.sql(SELECT))
      rel = filter_outcome(rel)
      rel.order(Arel.sql("#{format(SORTS.fetch(@sort), dir: @dir)}, u.name ASC, results.id ASC"))
    end

    private

    def filter_outcome(rel)
      case @outcome
      when 'all' then rel
      when 'attempted' then rel.where("#{OUTCOME_SQL} IN (?)", ATTEMPTED)
      else rel.where("#{OUTCOME_SQL} = ?", @outcome)
      end
    end
  end
end
