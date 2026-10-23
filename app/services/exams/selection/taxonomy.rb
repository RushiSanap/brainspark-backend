module Exams
  module Selection
    # Small cached lookups over subject > section > chapter > topic for one selection run.
    class Taxonomy
      LEVELS = %w[subject section chapter topic].freeze
      MODELS = { 'subject' => Subject, 'section' => Section, 'chapter' => Chapter, 'topic' => Topic }.freeze

      def self.level_index(level) = LEVELS.index(level.to_s)

      def initialize
        @names = {}
        @chapters = {}
      end

      def name(level, id)
        @names[level] ||= {}
        @names[level][id] ||= MODELS.fetch(level.to_s).unscoped.where(id: id).pick(:name) || "#{level} #{id}"
      end

      def chapter_of(level, id)
        return id if level.to_s == 'chapter'
        return nil unless level.to_s == 'topic'

        @chapters[id] ||= Topic.where(id: id).pick(:chapter_id)
      end

      # { 'subject' => id, 'section' => id, 'chapter' => id, 'topic' => id } for an id at `level` (levels below it are absent).
      def ancestors(level, id) # rubocop:disable Metrics/CyclomaticComplexity
        @ancestors ||= {}
        @ancestors[[level, id]] ||= begin
          chain = { level.to_s => id }
          case level.to_s
          when 'topic'
            chapter = Topic.joins(chapter: :section).where(id: id).pick(:chapter_id, 'sections.id', 'sections.subject_id')
            chain.merge!('chapter' => chapter[0], 'section' => chapter[1], 'subject' => chapter[2]) if chapter
          when 'chapter'
            row = Chapter.joins(:section).where(id: id).pick('sections.id', 'sections.subject_id')
            if row
              chain['section'] = row[0]
              chain['subject'] = row[1]
            end
          when 'section'
            chain['subject'] = Section.where(id: id).pick(:subject_id)
          end
          chain
        end
      end

      # Subjects that the given scope ids belong to (used for teacher permission checks).
      def subject_ids_for(level, ids)
        case level.to_s
        when 'subject' then ids
        when 'section' then Section.where(id: ids).distinct.pluck(:subject_id)
        when 'chapter' then Chapter.joins(:section).where(id: ids).distinct.pluck('sections.subject_id')
        when 'topic' then Topic.joins(chapter: :section).where(id: ids).distinct.pluck('sections.subject_id')
        else []
        end
      end
    end
  end
end
