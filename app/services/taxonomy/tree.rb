module Taxonomy
  # Loads the whole Subject > Section > Chapter > Topic tree (sections belong to one class of their subject) with question
  # counts at every level. `grade_id` keeps only the subjects taught in that class and that class's sections.
  class Tree < BaseService
    Result = Struct.new(:subjects, :sections, :chapters, :topics, :counts, :subject_grade_ids, keyword_init: true)

    def initialize(include_archived: false, grade_id: nil)
      super()
      @include_archived = include_archived
      @grade_id = grade_id.presence&.to_i
    end

    def call
      subjects = visible(@grade_id ? Subject.taught_in(@grade_id) : Subject.all).to_a
      sections = visible(Section.where(subject_id: subjects.map(&:id))).includes(:grade).reorder(:position, :id)
      sections = sections.where(grade_id: @grade_id) if @grade_id
      sections = sections.to_a
      chapters = visible(Chapter.where(section_id: sections.map(&:id))).reorder(:position, :id).to_a
      topics = visible(Topic.where(chapter_id: chapters.map(&:id))).reorder(:position, :id).to_a
      Result.new(subjects: subjects, sections: sections, chapters: chapters, topics: topics,
                 counts: counts, subject_grade_ids: Taxonomy::Tree.grade_ids_by_subject(subjects.map(&:id)))
    end

    # { subject_id => [grade_id, ...] } in class order.
    def self.grade_ids_by_subject(subject_ids)
      SubjectGrade.where(subject_id: subject_ids).joins(:grade).order('grades.level').pluck(:subject_id, :grade_id)
                  .group_by(&:first).transform_values { |rows| rows.map(&:last) }
    end

    private

    def visible(scope)
      @include_archived ? scope : scope.where(archived_at: nil)
    end

    def counts
      Taxonomy::Counts::COLUMNS.keys.index_with { |level| Taxonomy::Counts.for(level) }
    end
  end
end
