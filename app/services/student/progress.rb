module Student
  # Progress over time: score % and percentile per published exam, plus weak topics (accuracy < 50 % over recent exams).
  class Progress < BaseService
    RECENT_EXAMS = 5
    WEAK_BELOW = 50.0
    HISTORY_LIMIT = 30

    def initialize(student:, now: Time.current) # rubocop:disable Lint/MissingSuper
      @student = student
      @now = now
    end

    def call
      rows = published_results
      { exams: rows.map { |row| exam_point(*row) }, weak_topics: weak_topics(rows.last(RECENT_EXAMS).map(&:last)) }
    end

    private

    # [[exam, result], ...] oldest first, one per exam (the student's latest finished attempt)
    def published_results
      attempts = Attempt.where(student_id: @student.id, status: %w[submitted auto_submitted]).joins(:exam, :result)
                        .where(exams: { is_demo: false, status: 'published' }).where(exams: { results_published_at: ..@now })
                        .includes(:exam, :result).order(:attempt_number).to_a
      latest = attempts.group_by(&:exam_id).values.map(&:last)
      latest.sort_by { |a| a.exam.window_start_at || a.submitted_at }.last(HISTORY_LIMIT).map { |a| [a.exam, a.result] }
    end

    def exam_point(exam, result)
      visibility = Results::Visibility.new(exam)
      pct = pct(result.score, result.max_score)
      point = { exam_id: exam.id, title: exam.title, date: exam.window_start_at&.iso8601, score: result.score.to_f,
                max_score: result.max_score.to_f, percentage: pct }
      point[:percentile] = result.percentile&.to_f if visibility.rank?
      if visibility.comparison? && result.batch_id
        avg = Results::Stats.new(exam).average_score(Results::Stats.new(exam).counted.where(batch_id: result.batch_id))
        point[:batch_average_percentage] = pct(avg, result.max_score)
      end
      point
    end

    def pct(score, max)
      max.to_f.zero? ? nil : (score.to_f * 100 / max.to_f).round(2)
    end

    def weak_topics(results) # rubocop:disable Metrics/AbcSize
      totals = Hash.new { |h, k| h[k] = { name: nil, chapter_id: nil, correct: 0, attempted: 0 } }
      results.each do |result|
        Array(result.breakdown['topics']).each do |t|
          bucket = totals[t['id']]
          bucket[:name] = t['name']
          bucket[:chapter_id] = t['chapter_id']
          bucket[:correct] += t['correct'].to_i
          bucket[:attempted] += t['correct'].to_i + t['wrong'].to_i + t['partial'].to_i
        end
      end
      weak = totals.filter_map do |id, b|
        next if b[:attempted].zero?

        accuracy = (b[:correct] * 100.0 / b[:attempted]).round(2)
        next unless accuracy < WEAK_BELOW

        { topic_id: id, name: b[:name], chapter_id: b[:chapter_id], attempted: b[:attempted], correct: b[:correct], accuracy: accuracy }
      end
      weak.sort_by { |t| [t[:accuracy], -t[:attempted]] }
    end
  end
end
