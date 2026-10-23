module Analytics
  # Full rank list of an exam (counted attempts), filterable and searchable. Returns a Result relation whose rows carry
  # student_name, student_username, roll_number, eff_batch_id, batch_name, eff_batch_type, eff_location_id, location_name
  # and attempt_status (read them with AnalyticsRankRowSerializer).
  class RankList
    SELECT = <<~SQL.squish.freeze
      results.*, u.name AS student_name, u.username AS student_username, sp.roll_number AS roll_number,
      b.id AS eff_batch_id, b.name AS batch_name, b.batch_type AS eff_batch_type,
      l.id AS eff_location_id, l.name AS location_name, a.status AS attempt_status
    SQL
    SORTS = {
      'rank' => 'results.rank_overall %<dir>s NULLS LAST, results.score DESC',
      'score' => 'results.score %<dir>s',
      'name' => 'u.name %<dir>s',
      'accuracy' => 'results.accuracy %<dir>s NULLS LAST',
      'percentile' => 'results.percentile %<dir>s NULLS LAST',
      'time' => 'results.time_taken_seconds %<dir>s NULLS LAST'
    }.freeze

    def initialize(exam:, filters: Filters.new, batch_ids: nil, query: nil, sort: nil, dir: nil) # rubocop:disable Metrics/ParameterLists
      @exam = exam
      @filters = filters
      @batch_ids = batch_ids
      @query = query.to_s.strip.presence
      @sort = SORTS.key?(sort.to_s) ? sort.to_s : 'rank'
      @dir = dir.to_s.casecmp?('desc') ? 'DESC' : 'ASC'
    end

    def relation
      rel = ResultScope.new(exam_ids: @exam.id, filters: @filters, batch_ids: @batch_ids).relation.select(Arel.sql(SELECT))
      rel = search(rel) if @query
      rel.order(Arel.sql("#{format(SORTS.fetch(@sort), dir: @dir)}, u.name ASC, results.id ASC"))
    end

    # The first `limit` students by overall rank (ties share a rank and are all kept up to the limit).
    def top(limit)
      relation.reorder(Arel.sql('results.rank_overall ASC NULLS LAST, results.score DESC, u.name ASC, results.id ASC')).limit(limit)
    end

    private

    def search(rel)
      like = "%#{Result.sanitize_sql_like(@query)}%"
      rel.where('u.name ILIKE :q OR u.username ILIKE :q OR sp.roll_number ILIKE :q', q: like)
    end
  end
end
