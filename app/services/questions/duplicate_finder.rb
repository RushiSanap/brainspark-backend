module Questions
  # Finds near-duplicate questions with pg_trgm similarity on the current version's OCR text / question text.
  class DuplicateFinder < BaseService
    THRESHOLD = 0.5
    Match = Struct.new(:question, :similarity, keyword_init: true)

    # text: a string, or several strings (e.g. OCR text and typed text); the best score per question wins.
    def initialize(text:, exclude_id: nil, limit: 10)
      super()
      @texts = Array(text).map { |t| t.to_s.squish }.select { |t| t.length >= 8 }.uniq
      @exclude_id = exclude_id
      @limit = limit
    end

    def call
      return [] if @texts.empty?

      rows = @texts.flat_map { |text| Question.connection.select_rows(sql(text)) }
      rows = best_scores(rows)
      questions = Question.where(id: rows.map(&:first)).index_by(&:id)
      rows.filter_map do |id, score|
        question = questions[id.to_i]
        question && !question.imported? && Match.new(question: question, similarity: score.to_f.round(3))
      end
    end

    private

    def best_scores(rows)
      best = rows.group_by(&:first).map { |id, group| [id, group.map { |row| row[1].to_f }.max] }
      best.sort_by { |id, score| [-score, id.to_i] }.first(@limit)
    end

    def sql(text)
      t = Question.connection.quote(text)
      exclude = @exclude_id ? "AND q.id <> #{@exclude_id.to_i}" : ''
      <<~SQL.squish
        SELECT q.id, GREATEST(similarity(COALESCE(v.ocr_text, ''), #{t}), similarity(COALESCE(v.question_text, ''), #{t})) AS score
        FROM questions q
        JOIN question_versions v ON v.id = q.current_version_id
        WHERE q.status <> 'archived' #{exclude}
          AND (v.ocr_text % #{t} OR v.question_text % #{t})
          AND GREATEST(similarity(COALESCE(v.ocr_text, ''), #{t}), similarity(COALESCE(v.question_text, ''), #{t})) >= #{THRESHOLD}
        ORDER BY score DESC, q.id
        LIMIT #{@limit.to_i}
      SQL
    end
  end
end
