module Questions
  # Counts for the filter panel, computed over the SAME filters as the list.
  # Returns the question total, counts by difficulty / answer type / status / target exam, and counts for the next
  # taxonomy level below the deepest taxonomy filter (e.g. chapters inside the filtered section).
  class Facets < BaseService
    NEXT_LEVEL = { nil => :subject, subject: :section, section: :chapter, chapter: :topic, topic: :topic }.freeze
    MODELS = { subject: Subject, section: Section, chapter: Chapter, topic: Topic }.freeze

    def initialize(search)
      super()
      @search = search
      @scope = search.filtered.reorder(nil)
    end

    def call
      level = NEXT_LEVEL.fetch(deepest_filter)
      {
        total: @scope.count,
        difficulty: tally(:difficulty, Question.difficulties.keys),
        answer_type: tally(:answer_type, Question.answer_types.keys),
        status: tally(:status, Question.statuses.keys - %w[imported]),
        target_exams: target_exams,
        level: level.to_s,
        children: children(level)
      }
    end

    private

    def deepest_filter
      %i[topic chapter section subject].find { |level| @search.taxonomy_ids(level).any? }
    end

    def tally(column, keys)
      counts = @scope.group(column).count
      keys.index_with { |k| counts.fetch(k, 0) }
    end

    def target_exams
      counts = QuestionTargetExam.where(question_id: @scope.select(:id)).group(:target_exam_id).count
      TargetExam.where(id: counts.keys).map { |t| { id: t.id, name: t.name, count: counts[t.id] } }
    end

    def children(level)
      column = "#{level}_id"
      rows = @scope.group(column, :difficulty).count
      by_id = rows.each_with_object({}) do |((id, difficulty), n), acc|
        entry = acc[id] ||= { count: 0, difficulty: Question.difficulties.keys.index_with(0) }
        entry[:count] += n
        entry[:difficulty][difficulty] = n
      end
      MODELS.fetch(level).unscoped.where(id: by_id.keys).order(:position, :id).map do |record|
        { id: record.id, name: record.name, **by_id[record.id] }
      end
    end
  end
end
