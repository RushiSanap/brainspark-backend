module Analytics
  # Batch dashboard: average score % per exam over time, participation rate and the chapter weakness heat map.
  class BatchReport < BaseService
    DEFAULT_TREND = 20

    def initialize(access:, batch:, exams: Heatmap::DEFAULT_EXAMS, trend_exams: DEFAULT_TREND, now: Time.current)
      super()
      @access = access
      @batch = batch
      @heatmap_exams = exams
      @trend_exams = trend_exams.to_i.clamp(1, 100)
      @now = now
    end

    def call
      rows = exams.map { |exam| exam_row(exam, participation[exam.id], scores[exam.id]) }
      heat = Heatmap.call(access: @access, batch_ids: [@batch.id], exams: @heatmap_exams, now: @now)
      assigned = rows.sum { |r| r[:assigned] }
      attempted = rows.sum { |r| r[:attempted] }
      {
        batch: batch_payload,
        participation_rate: assigned.positive? ? (attempted * 100.0 / assigned).round(2) : nil,
        avg_score_pct: average_pct(rows),
        exams: rows,
        heatmap: { exam_ids: heat[:batches].first[:exam_ids], chapters: heat[:chapters], cells: heat[:cells].map do |c|
          c.except(:batch_id)
        end }
      }
    end

    private

    # Chronological (oldest first).
    def exams
      @exams ||= BatchExams.recent(@access, @batch.id, @trend_exams, now: @now)
    end

    def exam_ids
      exams.map(&:id)
    end

    def batch_payload
      course = @batch.course
      { id: @batch.id, name: @batch.name, batch_type: @batch.batch_type, academic_year: @batch.academic_year,
        course: course.name, grade: course.grade.name, location: { id: course.location_id, name: course.location.name },
        students: @batch.student_profiles.count }
    end

    # assigned = batch students on the roster; attempted = those with an attempt.
    def participation
      @participation ||= Roster.base.where(exam_id: exam_ids).where(sp: { batch_id: @batch.id }).group('exam_students.exam_id')
                               .pluck(Arel.sql('exam_students.exam_id, COUNT(*), COUNT(la.id)'))
                               .to_h { |exam_id, assigned, attempted| [exam_id, { assigned: assigned, attempted: attempted }] }
    end

    def scores
      @scores ||= begin
        rel = ResultScope.new(exam_ids: exam_ids, filters: Filters.new(batch_id: @batch.id)).relation.unscope(:order)
        sql = rel.group('results.exam_id').select(Arel.sql(<<~SQL.squish)).to_sql
          results.exam_id AS exam_id, COUNT(*) AS participants, AVG(results.score) AS avg_score, MAX(results.score) AS highest,
          MAX(results.max_score) AS max_score,
          AVG(CASE WHEN results.max_score > 0 THEN results.score * 100.0 / results.max_score END) AS avg_score_pct
        SQL
        Result.connection.select_all(sql).index_by { |r| r['exam_id'].to_i }
      end
    end

    def exam_row(exam, part, score) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      part ||= { assigned: 0, attempted: 0 }
      {
        exam_id: exam.id, title: exam.title, category: exam.category, date: exam.window_start_at&.iso8601,
        assigned: part[:assigned], attempted: part[:attempted],
        participation_rate: part[:assigned].positive? ? (part[:attempted] * 100.0 / part[:assigned]).round(2) : nil,
        participants: score ? score['participants'].to_i : 0,
        avg_score: score && score['avg_score']&.to_f&.round(2), highest: score && score['highest']&.to_f,
        max_score: score ? score['max_score']&.to_f : exam.total_marks.to_f,
        avg_score_pct: score && score['avg_score_pct']&.to_f&.round(2)
      }
    end

    def average_pct(rows)
      with = rows.select { |r| r[:participants].positive? && r[:avg_score_pct] }
      total = with.sum { |r| r[:participants] }
      return nil if total.zero?

      (with.sum { |r| r[:avg_score_pct] * r[:participants] } / total).round(2)
    end
  end
end
