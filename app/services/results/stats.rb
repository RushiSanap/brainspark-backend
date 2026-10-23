module Results
  # Exam-level statistics over the counted results (each student's latest finished attempt that has a result).
  class Stats
    BREAKDOWN_KEYS = %w[parts sections chapters topics].freeze

    def initialize(exam)
      @exam = exam
    end

    def counted
      Result.where(exam_id: @exam.id).where(attempt_id: counted_attempt_ids)
    end

    def total = counted.count

    def total_in_location(location_id) = location_id ? counted.where(location_id: location_id).count : nil

    def total_in_batch(batch_id) = batch_id ? counted.where(batch_id: batch_id).count : nil

    def topper_score = counted.maximum(:score)&.to_f

    def average_score(scope = counted) = scope.average(:score)&.to_f&.round(2)

    # { 'parts' => { id => { avg_score:, avg_accuracy: } }, ... } for the students of one batch (or everybody when nil).
    def breakdown_averages(batch_id: nil) # rubocop:disable Metrics/CyclomaticComplexity
      scope = batch_id ? counted.where(batch_id: batch_id) : counted
      sums = BREAKDOWN_KEYS.index_with { Hash.new { |h, k| h[k] = { scores: [], accuracies: [] } } }
      scope.pluck(:breakdown).each do |breakdown|
        BREAKDOWN_KEYS.each do |key|
          Array(breakdown[key]).each do |entry|
            bucket = sums[key][entry['id']]
            bucket[:scores] << entry['score'].to_f
            bucket[:accuracies] << entry['accuracy'].to_f if entry['accuracy']
          end
        end
      end
      sums.transform_values { |groups| groups.transform_values { |b| average_of(b) } }
    end

    private

    def average_of(bucket)
      {
        avg_score: (bucket[:scores].sum / bucket[:scores].size).round(2),
        avg_accuracy: bucket[:accuracies].empty? ? nil : (bucket[:accuracies].sum / bucket[:accuracies].size).round(2)
      }
    end

    def counted_attempt_ids
      Attempt.joins(:result).where(exam_id: @exam.id, status: %w[submitted auto_submitted])
             .select('DISTINCT ON (attempts.student_id) attempts.id')
             .order('attempts.student_id, attempts.attempt_number DESC')
    end
  end
end
