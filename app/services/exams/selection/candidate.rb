module Exams
  module Selection
    # A bank question reduced to what the selection engine needs (kept in memory so a run is a handful of queries).
    Candidate = Struct.new(:id, :subject_id, :section_id, :chapter_id, :topic_id, :difficulty, :answer_type, :usage_count, :last_used_at) do
      def self.from_scope(relation)
        relation.pluck(*members).map { |row| new(*row) }
      end
    end
  end
end
