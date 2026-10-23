# One row of the exam rank list. object: Result selected through Analytics::RankList.
class AnalyticsRankRowSerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/AbcSize
    r = object
    max = r.max_score.to_f
    {
      result_id: r.id,
      attempt_id: r.attempt_id,
      rank_overall: r.rank_overall,
      rank_location: r.rank_location,
      rank_batch: r.rank_batch,
      student: { id: r.student_id, name: r[:student_name], username: r[:student_username], roll_number: r[:roll_number] },
      batch: r[:eff_batch_id] && { id: r[:eff_batch_id], name: r[:batch_name], batch_type: r[:eff_batch_type] },
      location: r[:eff_location_id] && { id: r[:eff_location_id], name: r[:location_name] },
      score: r.score.to_f,
      max_score: max,
      score_pct: max.positive? ? (r.score.to_f * 100 / max).round(2) : nil,
      percentile: r.percentile&.to_f,
      accuracy: r.accuracy&.to_f,
      correct_count: r.correct_count,
      wrong_count: r.wrong_count,
      partial_count: r.partial_count,
      unattempted_count: r.unattempted_count,
      time_taken_seconds: r.time_taken_seconds,
      attempt_status: r[:attempt_status]
    }
  end
end
