module Analytics
  # Whole-exam summary: roster counts, score statistics, score histogram and per-group comparisons.
  # Statistics cover the counted attempt of each student (see CountedAttempts) and respect the filters.
  class ExamSummary < BaseService
    DEFAULT_BINS = 10
    MAX_BINS = 200
    STATS_SQL = <<~SQL.squish.freeze
      COUNT(*) AS participants,
      MAX(results.score) AS highest,
      MIN(results.score) AS lowest,
      AVG(results.score) AS mean,
      percentile_cont(0.5) WITHIN GROUP (ORDER BY results.score) AS median,
      STDDEV_POP(results.score) AS std_dev,
      AVG(results.accuracy) AS avg_accuracy,
      AVG(results.time_taken_seconds) AS avg_time_seconds,
      MAX(results.max_score) AS max_score,
      AVG(CASE WHEN results.max_score > 0 THEN results.score * 100.0 / results.max_score END) AS avg_score_pct
    SQL
    GROUPS = {
      'batch' => { select: 'b.id AS group_id, b.name AS group_name, l.name AS group_extra', group: 'b.id, b.name, l.name',
                   extra: :location },
      'location' => { select: 'l.id AS group_id, l.name AS group_name', group: 'l.id, l.name' },
      'batch_type' => { select: 'b.batch_type AS group_id, b.batch_type AS group_name', group: 'b.batch_type' }
    }.freeze

    def initialize(exam:, filters: Filters.new, group_by: nil, bucket_width: nil, now: Time.current)
      super()
      @exam = exam
      @filters = filters
      @group_by = group_by.presence
      @bucket_width = bucket_width.presence&.to_f
      @now = now
      raise UnprocessableError, "group_by must be one of #{GROUPS.keys.join(', ')}" if @group_by && !GROUPS.key?(@group_by)
      raise UnprocessableError, 'bucket_width must be greater than 0' if @bucket_width && !@bucket_width.positive?
    end

    def call
      stats = overall_stats
      data = {
        exam: exam_payload,
        filters: @filters.to_h,
        roster: Roster.new(exam: @exam, filters: @filters).counts(now: @now),
        scores: stats,
        histogram: histogram(stats)
      }
      data[:comparisons] = comparisons if @group_by
      data
    end

    private

    def results
      @results ||= ResultScope.new(exam_ids: @exam.id, filters: @filters).relation.unscope(:order)
    end

    def exam_payload
      { id: @exam.id, title: @exam.title, status: @exam.status, phase: @exam.phase(@now), total_marks: @exam.total_marks.to_f,
        results_published: @exam.results_published? }
    end

    def overall_stats
      row = Result.connection.select_one(results.select(Arel.sql(STATS_SQL)).to_sql)
      format_stats(row, fallback_max: @exam.total_marks)
    end

    def format_stats(row, fallback_max: nil)
      count = row['participants'].to_i
      {
        participants: count,
        highest: num(row['highest']),
        lowest: num(row['lowest']),
        mean: num(row['mean']),
        median: num(row['median']),
        std_dev: num(row['std_dev']),
        avg_accuracy: num(row['avg_accuracy']),
        avg_time_seconds: num(row['avg_time_seconds']),
        avg_score_pct: num(row['avg_score_pct']),
        max_score: (row['max_score'] || (fallback_max if count.zero?))&.to_f
      }
    end

    def comparisons
      spec = GROUPS.fetch(@group_by)
      rows = Result.connection.select_all(results.select(Arel.sql("#{spec[:select]}, #{STATS_SQL}")).group(Arel.sql(spec[:group]))
                                                 .order(Arel.sql('group_name')).to_sql).to_a
      rows.map do |row|
        group = { id: row['group_id'], name: row['group_name'] }
        group[:location] = row['group_extra'] if spec[:extra]
        group.merge(format_stats(row))
      end
    end

    def histogram(stats)
      return { bucket_width: nil, buckets: [] } if stats[:participants].zero?

      low = [0.0, stats[:lowest]].min
      high = [stats[:max_score].to_f, stats[:highest]].max
      width = @bucket_width || auto_width(low, high)
      low = (low / width).floor * width if @bucket_width
      bins = [((high - low) / width).ceil, 1].max
      raise UnprocessableError, "bucket_width is too small (more than #{MAX_BINS} buckets)" if bins > MAX_BINS

      counts = bucket_counts(low, width, bins)
      buckets = Array.new(bins) do |i|
        { from: (low + (i * width)).round(2), to: (low + ((i + 1) * width)).round(2), count: counts.fetch(i, 0) }
      end
      { bucket_width: width.round(4), buckets: buckets }
    end

    def auto_width(low, high)
      span = high - low
      span.positive? ? span / DEFAULT_BINS : 1.0
    end

    def bucket_counts(low, width, bins)
      index = Result.sanitize_sql_array(['LEAST(FLOOR((results.score - ?) / ?), ?)', low, width, bins - 1])
      rows = Result.connection.select_all(results.select(Arel.sql("#{index}::int AS bucket, COUNT(*) AS n"))
                                                 .group(Arel.sql('1')).to_sql)
      rows.to_h { |r| [r['bucket'].to_i, r['n'].to_i] }
    end

    def num(value)
      value&.to_f&.round(2)
    end
  end
end
