module Analytics
  # Results (one per student, the counted attempt) for one or several exams, joined to the student's batch and location,
  # with the location/batch/batch_type filters and an optional teacher restriction applied.
  #
  # Aliases available to callers: u (users), sp (student_profiles), b (batches), c (courses), l (locations),
  # a (the attempt). The effective batch is results.batch_id, falling back to the student's current batch.
  class ResultScope
    JOINS = <<~SQL.squish.freeze
      JOIN attempts a ON a.id = results.attempt_id
      JOIN users u ON u.id = results.student_id
      LEFT JOIN student_profiles sp ON sp.user_id = results.student_id
      LEFT JOIN batches b ON b.id = COALESCE(results.batch_id, sp.batch_id)
      LEFT JOIN courses c ON c.id = b.course_id
      LEFT JOIN locations l ON l.id = COALESCE(results.location_id, c.location_id)
    SQL
    LOCATION_EXPR = 'COALESCE(results.location_id, c.location_id)'.freeze

    def initialize(exam_ids:, filters: Filters.new, batch_ids: nil, student_id: nil)
      @exam_ids = Array(exam_ids)
      @filters = filters
      @batch_ids = batch_ids
      @student_id = student_id
    end

    def relation
      rel = Result.where(attempt_id: CountedAttempts.subquery(exam_ids: @exam_ids, student_id: @student_id)).joins(JOINS)
      rel = @filters.apply(rel, location_expr: LOCATION_EXPR)
      rel = rel.where(b: { id: @batch_ids }) unless @batch_ids.nil?
      rel
    end

    def attempt_ids
      relation.select('results.attempt_id')
    end
  end
end
