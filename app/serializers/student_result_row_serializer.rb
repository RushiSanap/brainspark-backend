# One line of the student's results list.
# object: Attempt (finished). options: result: Result|nil
class StudentResultRowSerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/AbcSize
    exam = object.exam
    published = exam.results_published?
    visibility = Results::Visibility.new(exam)
    result = options[:result]
    data = {
      exam_id: exam.id, title: exam.title, category: exam.category, date: time(exam.window_start_at),
      attempt_id: object.id, attempt_status: object.status, submitted_at: time(object.submitted_at),
      result_status: published ? 'published' : 'awaiting', results_published_at: time(exam.results_published_at),
      score: nil, max_score: nil, percentage: nil, rank: nil, percentile: nil
    }
    return data unless published && result

    data.merge!(score: result.score.to_f, max_score: result.max_score.to_f,
                percentage: result.max_score.to_f.zero? ? nil : (result.score.to_f * 100 / result.max_score.to_f).round(2))
    if visibility.rank?
      data[:rank] = result.rank_overall
      data[:percentile] = result.percentile&.to_f
    end
    data
  end
end
