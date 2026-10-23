module Evaluation
  # Evaluation::RankExam.call(exam:) -> Integer (students ranked)
  # Ranks the counted attempt of every student (their latest finished attempt that has a result; a retest replaces the
  # earlier attempt) overall, per location and per batch (the snapshot stored on the result).
  # Order: score desc, fewer wrong answers, less time taken. Students equal on all three share a rank (1, 1, 3 ...).
  # Percentile = share of ranked students strictly below you (overall), 0..100.
  # Students who never started have no attempt and are not ranked. Demo exams are never ranked.
  class RankExam < BaseService
    def initialize(exam:) # rubocop:disable Lint/MissingSuper
      @exam = exam
    end

    def call # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      return 0 if @exam.is_demo?

      counted = counted_results
      overall = rank_group(counted)
      by_location = counted.group_by(&:location_id).reject { |k, _| k.nil? }.transform_values { |rs| rank_group(rs) }
      by_batch = counted.group_by(&:batch_id).reject { |k, _| k.nil? }.transform_values { |rs| rank_group(rs) }

      counted.each do |result|
        apply(result, overall[result.id], by_location.dig(result.location_id, result.id), by_batch.dig(result.batch_id, result.id))
      end
      clear_superseded(counted)
      counted.size
    end

    private

    def counted_results
      rows = @exam.results.joins(:attempt).where(attempts: { status: %w[submitted auto_submitted] })
                  .select('results.*, attempts.attempt_number AS counted_attempt_number').to_a
      rows.group_by(&:student_id).values.map { |rs| rs.max_by { |r| r[:counted_attempt_number] } }
    end

    def sort_key(result)
      [-result.score, result.wrong_count, result.time_taken_seconds || Float::INFINITY]
    end

    # -> { result_id => { rank:, percentile: } }
    def rank_group(results)
      sorted = results.sort_by { |r| [sort_key(r), r.id] }
      total = sorted.size
      ranks = {}
      position = 0
      sorted.chunk_while { |a, b| sort_key(a) == sort_key(b) }.each do |tie|
        below = total - (position + tie.size)
        tie.each { |r| ranks[r.id] = { rank: position + 1, percentile: (below * 100.0 / total).round(2) } }
        position += tie.size
      end
      ranks
    end

    def apply(result, overall, location, batch)
      attrs = { rank_overall: overall[:rank], percentile: overall[:percentile], rank_location: location&.fetch(:rank),
                rank_batch: batch&.fetch(:rank) }
      current = result.attributes.slice(*attrs.keys.map(&:to_s)).symbolize_keys
      current[:percentile] = current[:percentile]&.to_f
      return if current == attrs

      Result.where(id: result.id).update_all(attrs.merge(updated_at: Time.current)) # rubocop:disable Rails/SkipsModelValidations
    end

    def clear_superseded(counted)
      Result.where(exam_id: @exam.id).where.not(id: counted.map(&:id))
            .where.not(rank_overall: nil).update_all(rank_overall: nil, rank_location: nil, rank_batch: nil, percentile: nil) # rubocop:disable Rails/SkipsModelValidations
    end
  end
end
