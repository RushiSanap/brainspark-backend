# The result page of one published exam, for the student who owns it.
# object: Result. options: context: Student::ResultContext
# Rank / percentile / comparison appear only when the exam's result_visibility allows (own_rank, full_list).
class StudentResultSerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/AbcSize
    data = {
      exam: exam_payload,
      attempt: { id: attempt.id, attempt_number: attempt.attempt_number, status: attempt.status, submit_reason: attempt.submit_reason,
                 started_at: time(attempt.started_at), submitted_at: time(attempt.submitted_at) },
      score: result.score.to_f, max_score: result.max_score.to_f, percentage: percentage,
      accuracy: result.accuracy&.to_f, correct_count: result.correct_count, wrong_count: result.wrong_count,
      partial_count: result.partial_count, unattempted_count: result.unattempted_count,
      time_taken_seconds: result.time_taken_seconds, evaluated_at: time(result.evaluated_at),
      visibility: exam.result_visibility, breakdown: breakdown, question_times: question_times,
      review: { show_answers: exam.show_answers, show_solutions: exam.show_solutions },
      objections: { allowed: exam.allow_objections, deadline_at: time(exam.objection_deadline_at), open: objections_open? },
      downloads: downloads
    }
    data.merge!(ranking) if visibility.rank?
    data[:comparison] = comparison if visibility.comparison?
    data
  end

  private

  def context = options.fetch(:context)
  def result = object
  def exam = context.exam
  def attempt = context.attempt
  def visibility = context.visibility
  def stats = @stats ||= Results::Stats.new(exam)

  def exam_payload
    { id: exam.id, title: exam.title, category: exam.category, total_questions: exam.total_questions, total_marks: exam.total_marks.to_f,
      duration_minutes: exam.duration_minutes, date: time(exam.window_start_at), results_published_at: time(exam.results_published_at) }
  end

  def percentage
    result.max_score.to_f.zero? ? nil : (result.score.to_f * 100 / result.max_score.to_f).round(2)
  end

  def ranking
    {
      rank: { overall: result.rank_overall, location: result.rank_location, batch: result.rank_batch,
              overall_total: stats.total, location_total: stats.total_in_location(result.location_id),
              batch_total: stats.total_in_batch(result.batch_id) },
      percentile: result.percentile&.to_f
    }
  end

  def comparison
    batch_scope = result.batch_id ? stats.counted.where(batch_id: result.batch_id) : nil
    {
      topper_score: stats.topper_score, overall_average: stats.average_score,
      batch_average: batch_scope && stats.average_score(batch_scope),
      breakdown_batch_average: stats.breakdown_averages(batch_id: result.batch_id)
    }
  end

  def breakdown
    result.breakdown.presence || { 'parts' => [], 'sections' => [], 'chapters' => [], 'topics' => [] }
  end

  def question_times
    order = attempt.question_order
    rows = attempt.responses.includes(:exam_question).index_by(&:exam_question_id)
    order.each_with_index.filter_map do |eq_id, idx|
      response = rows[eq_id]
      next unless response

      { number: idx + 1, exam_question_id: eq_id, part_id: response.exam_question.exam_part_id,
        time_spent_seconds: response.time_spent_seconds, outcome: response.outcome, marks_awarded: response.marks_awarded&.to_f }
    end
  end

  def objections_open?
    exam.allow_objections && (exam.objection_deadline_at.nil? || Time.current <= exam.objection_deadline_at)
  end

  def downloads
    base = "/api/v1/student/results/#{exam.id}"
    {
      scorecard_pdf: "#{base}/scorecard.pdf", summary_pdf: "#{base}/summary.pdf",
      response_sheet_pdf: visibility.answers? || visibility.solutions? ? "#{base}/response_sheet.pdf" : nil
    }
  end
end
