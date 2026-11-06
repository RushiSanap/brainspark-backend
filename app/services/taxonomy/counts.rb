module Taxonomy
  # Question counts per taxonomy node: { id => { total:, ready:, draft:, needs_review:, archived: } }.
  # `total` excludes archived questions.
  class Counts
    COLUMNS = { subject: :subject_id, section: :section_id, chapter: :chapter_id, topic: :topic_id }.freeze
    EMPTY = { total: 0, ready: 0, draft: 0, needs_review: 0, archived: 0 }.freeze

    def self.for(level, scope: Question.listed)
      column = COLUMNS.fetch(level)
      result = Hash.new { EMPTY }
      scope.group(column, :status).count.each do |(id, status), n|
        row = result.fetch(id) { result[id] = EMPTY.dup }
        row[status.to_sym] = n if row.key?(status.to_sym)
        row[:total] += n unless status == 'archived'
      end
      result
    end

    # Sums the counts of children into their parent: { parent_id => counts }.
    def self.rollup(child_counts, parent_of)
      child_counts.each_with_object({}) do |(child_id, counts), acc|
        parent_id = parent_of[child_id]
        next unless parent_id

        row = acc[parent_id] ||= EMPTY.dup
        counts.each { |k, v| row[k] += v }
      end
    end
  end
end
