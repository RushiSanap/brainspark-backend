module Analytics
  # One student's report: every exam (score %, ranks, percentile), trend, weak/strong chapters and topics, attendance.
  # Teachers only see exams they created.
  class StudentReport < BaseService
    T = Thresholds
    LEVELS = {
      'chapter' => { table: 'chapters', fk: 'q.chapter_id', parent: 'JOIN sections par ON par.id = t.section_id' },
      'topic' => { table: 'topics', fk: 'q.topic_id', parent: 'JOIN chapters par ON par.id = t.chapter_id' }
    }.freeze

    def initialize(access:, student:, now: Time.current)
      super()
      @access = access
      @student = student
      @now = now
    end

    def call
      rows = exam_rows
      pcts = rows.filter_map { |r| r[:score_pct] }
      chapters = topic_scores('chapter')
      topics = topic_scores('topic')
      {
        student: student_payload,
        summary: summary(pcts),
        exams: rows,
        trend: trend(pcts),
        chapters: chapters, topics: topics,
        weak_chapters: pick(chapters, 'weak'), strong_chapters: pick(chapters, 'strong'),
        weak_topics: pick(topics, 'weak'), strong_topics: pick(topics, 'strong'),
        attendance: attendance
      }
    end

    private

    def profile = @student.student_profile

    def student_payload
      batch = profile&.batch
      { id: @student.id, name: @student.name, username: @student.username, roll_number: profile&.roll_number,
        batch: batch && { id: batch.id, name: batch.name, batch_type: batch.batch_type },
        location: batch && { id: batch.course.location_id, name: batch.course.location.name } }
    end

    def counted_ids
      CountedAttempts.subquery(exam_ids: @access.exam_scope.select(:id), student_id: @student.id)
    end

    def exam_rows # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      results = Result.where(attempt_id: counted_ids).joins(:exam)
                      .order(Arel.sql('COALESCE(exams.window_start_at, exams.created_at) ASC, exams.id ASC'))
                      .select('results.*', 'exams.title AS exam_title', 'exams.category AS exam_category',
                              'exams.window_start_at AS exam_date')
                      .to_a
      averages = batch_averages(results)
      results.map do |r|
        max = r.max_score.to_f
        { exam_id: r.exam_id, title: r[:exam_title], category: r[:exam_category], date: r[:exam_date]&.in_time_zone&.iso8601,
          score: r.score.to_f, max_score: max, score_pct: max.positive? ? (r.score.to_f * 100 / max).round(2) : nil,
          rank_overall: r.rank_overall, rank_location: r.rank_location, rank_batch: r.rank_batch,
          percentile: r.percentile&.to_f, accuracy: r.accuracy&.to_f,
          batch_avg_pct: averages[[r.exam_id, r.batch_id || profile&.batch_id]] }
      end
    end

    # Average score % of the student's batch in each of their exams (for the "you vs batch" line).
    def batch_averages(results) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      return {} if results.empty?

      batch_ids = results.filter_map { |r| r.batch_id || profile&.batch_id }.uniq
      rel = ResultScope.new(exam_ids: results.map(&:exam_id).uniq, batch_ids: batch_ids).relation.unscope(:order)
                       .group('results.exam_id', 'b.id')
                       .select(Arel.sql('results.exam_id AS exam_id, b.id AS batch_id, ' \
                                        'AVG(CASE WHEN results.max_score > 0 THEN results.score * 100.0 / results.max_score END) ' \
                                        'AS avg_pct'))
      rows = Result.connection.select_all(rel.to_sql)
      rows.to_h { |r| [[r['exam_id'].to_i, r['batch_id'].to_i], r['avg_pct']&.to_f&.round(2)] }
    end

    def summary(pcts)
      { exams_taken: pcts.size, avg_score_pct: pcts.empty? ? nil : (pcts.sum / pcts.size).round(2),
        best_score_pct: pcts.max, latest_score_pct: pcts.last }
    end

    # slope = least-squares change of score % per exam; delta = latest score % minus the mean of the earlier ones.
    def trend(pcts)
      return { direction: 'insufficient', slope: nil, delta: nil, points: pcts } if pcts.size < 2

      n = pcts.size
      mean_x = (n - 1) / 2.0
      mean_y = pcts.sum / n
      slope = pcts.each_with_index.sum { |y, x| (x - mean_x) * (y - mean_y) } / pcts.each_index.sum { |x| (x - mean_x)**2 }
      earlier = pcts[0...-1]
      delta = pcts.last - (earlier.sum / earlier.size)
      direction = if slope > 1
                    'up'
                  elsif slope < -1
                    'down'
                  else
                    'flat'
                  end
      { direction: direction, slope: slope.round(2), delta: delta.round(2), points: pcts }
    end

    def topic_scores(level)
      spec = LEVELS.fetch(level)
      sql = <<~SQL.squish
        SELECT t.id AS id, t.name AS name, par.name AS parent,
               COUNT(*) FILTER (WHERE rsp.outcome IN ('correct','wrong','partial')) AS attempted,
               COUNT(*) FILTER (WHERE rsp.outcome = 'correct') AS correct
        FROM responses rsp
        JOIN exam_questions eq ON eq.id = rsp.exam_question_id
        JOIN questions q ON q.id = eq.question_id
        JOIN #{spec[:table]} t ON t.id = #{spec[:fk]}
        #{spec[:parent]}
        WHERE rsp.attempt_id IN (#{counted_ids.to_sql})
        GROUP BY t.id, t.name, par.name
        HAVING COUNT(*) FILTER (WHERE rsp.outcome IN ('correct','wrong','partial')) > 0
        ORDER BY t.name
      SQL
      Result.connection.select_all(sql).map do |r|
        attempted = r['attempted'].to_i
        correct = r['correct'].to_i
        accuracy = (correct * 100.0 / attempted).round(2)
        { id: r['id'].to_i, name: r['name'], parent: r['parent'], attempted: attempted, correct: correct, accuracy: accuracy,
          rating: rating(attempted, accuracy) }
      end
    end

    def rating(attempted, accuracy)
      return 'insufficient' if attempted < T::STUDENT_MIN_SAMPLE
      return 'weak' if accuracy < T::STUDENT_WEAK_BELOW
      return 'strong' if accuracy >= T::STUDENT_STRONG_FROM

      'average'
    end

    # Five weakest (lowest accuracy first) or strongest (highest first) rated items.
    def pick(items, rating)
      sorted = items.select { |i| i[:rating] == rating }.sort_by { |i| [i[:accuracy], i[:name]] }
      (rating == 'weak' ? sorted : sorted.reverse).first(5)
    end

    def attendance
      row = Roster.base.where(student_id: @student.id).where(exam_id: @access.exam_scope.select(:id))
                  .where("exams.status = 'published' AND exams.window_start_at <= ?", @now)
                  .pick(Arel.sql('COUNT(*), COUNT(la.id)'))
      assigned, attempted = row
      { assigned: assigned.to_i, attempted: attempted.to_i, absent: assigned.to_i - attempted.to_i,
        rate: assigned.to_i.positive? ? (attempted * 100.0 / assigned).round(2) : nil }
    end
  end
end
