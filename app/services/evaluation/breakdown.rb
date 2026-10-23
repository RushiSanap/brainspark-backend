module Evaluation
  # Aggregates scored rows into the Result#breakdown JSON:
  #   { parts: [...], sections: [...], chapters: [...], topics: [...] }
  # every entry: id, name, questions, correct, wrong, partial, unattempted, dropped, score, max_score, accuracy, avg_time_seconds.
  # Excluded (dropped_mode excluded) questions are not passed in.
  class Breakdown
    Row = Struct.new(:exam_question, :mark, :time_spent, keyword_init: true)

    def self.call(rows) = new(rows).call

    def initialize(rows)
      @rows = rows
    end

    def call
      {
        parts: group(->(r) { r.exam_question.exam_part }),
        sections: group(->(r) { r.exam_question.question.section }),
        chapters: group(->(r) { r.exam_question.question.chapter }),
        topics: group(->(r) { r.exam_question.question.topic }, extra: ->(topic) { { chapter_id: topic.chapter_id } })
      }
    end

    private

    def group(keyer, extra: nil)
      entries = @rows.group_by { |r| keyer.call(r) }.map do |record, rows|
        entry = stats(rows).merge(id: record.id, name: record.name)
        entry.merge!(extra.call(record)) if extra
        entry
      end
      entries.sort_by { |e| e[:id] }.map { |e| ordered(e) }
    end

    def ordered(entry)
      head = entry.slice(:id, :name)
      head.merge(entry.except(:id, :name))
    end

    def stats(rows)
      counts = rows.map { |r| r.mark.outcome }.tally
      correct = counts.fetch('correct', 0)
      attempted = correct + counts.fetch('wrong', 0) + counts.fetch('partial', 0)
      {
        questions: rows.size, correct: correct, wrong: counts.fetch('wrong', 0), partial: counts.fetch('partial', 0),
        unattempted: counts.fetch('unattempted', 0), dropped: counts.fetch('dropped', 0),
        score: rows.sum { |r| r.mark.marks }.to_f, max_score: rows.sum { |r| r.exam_question.marks.to_d }.to_f,
        accuracy: attempted.zero? ? nil : (correct * 100.0 / attempted).round(2),
        avg_time_seconds: (rows.sum(&:time_spent).to_f / rows.size).round(1)
      }
    end
  end
end
