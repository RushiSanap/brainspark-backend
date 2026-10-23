module Analytics
  # Chapter x batch accuracy matrix over each batch's most recent exams. accuracy = correct / attempted * 100, where
  # attempted counts correct + wrong + partial responses of the students of that batch. A missing cell means "no data".
  class Heatmap < BaseService
    DEFAULT_EXAMS = 5
    MAX_EXAMS = 50

    def initialize(access:, batch_ids:, exams: DEFAULT_EXAMS, now: Time.current)
      super()
      @access = access
      @batch_ids = Array(batch_ids).map(&:to_i).uniq
      @exams = exams.to_i.clamp(1, MAX_EXAMS)
      @now = now
    end

    def call
      batches = @batch_ids.map { |id| @access.batch!(id) }
      exams_by_batch = batches.to_h { |b| [b.id, BatchExams.recent(@access, b.id, @exams, now: @now)] }
      cells = cells_for(exams_by_batch)
      {
        batches: batches.map { |b| batch_payload(b, exams_by_batch[b.id]) },
        chapters: chapters(cells.pluck(:chapter_id).uniq),
        cells: cells
      }
    end

    private

    def batch_payload(batch, exams)
      { id: batch.id, name: batch.name, batch_type: batch.batch_type, exam_ids: exams.map(&:id) }
    end

    def cells_for(exams_by_batch) # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity
      pairs = exams_by_batch.flat_map { |batch_id, exams| exams.map { |e| [batch_id, e.id] } }
      return [] if pairs.empty?

      values = pairs.map { |b, e| "(#{b.to_i}, #{e.to_i})" }.join(', ')
      rel = ResultScope.new(exam_ids: pairs.map(&:last).uniq).relation.unscope(:order)
                       .joins("JOIN (VALUES #{values}) pairs(batch_id, exam_id) " \
                              'ON pairs.batch_id = b.id AND pairs.exam_id = results.exam_id')
                       .joins('JOIN responses rsp ON rsp.attempt_id = results.attempt_id ' \
                              'JOIN exam_questions eq ON eq.id = rsp.exam_question_id JOIN questions q ON q.id = eq.question_id')
                       .group('b.id', 'q.chapter_id')
                       .select(Arel.sql('b.id AS batch_id, q.chapter_id AS chapter_id, ' \
                                        "COUNT(*) FILTER (WHERE rsp.outcome IN ('correct','wrong','partial')) AS attempted, " \
                                        "COUNT(*) FILTER (WHERE rsp.outcome = 'correct') AS correct"))
      Result.connection.select_all(rel.to_sql).filter_map do |r|
        attempted = r['attempted'].to_i
        next if attempted.zero?

        correct = r['correct'].to_i
        { batch_id: r['batch_id'].to_i, chapter_id: r['chapter_id'].to_i, attempted: attempted, correct: correct,
          accuracy: (correct * 100.0 / attempted).round(2) }
      end
    end

    def chapters(ids)
      Chapter.where(id: ids).includes(section: :subject).order(:name).map do |c|
        { id: c.id, name: c.name, section: c.section.name, subject: c.section.subject.name }
      end
    end
  end
end
