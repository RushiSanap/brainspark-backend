module Taxonomy
  # Copies a subject's sections, chapters and topics from one of its classes to another (never the questions).
  # Names that already exist in the target class are skipped, so it is safe to run again.
  class CopyClass < BaseService
    Result = Struct.new(:sections, :chapters, :topics, keyword_init: true)

    def initialize(subject:, from_grade_id:, to_grade_id:)
      super()
      @subject = subject
      @from = from_grade_id.to_i
      @to = to_grade_id.to_i
    end

    def call
      guard!
      result = Result.new(sections: 0, chapters: 0, topics: 0)
      ActiveRecord::Base.transaction do
        sections.each { |section| copy_section(section, result) }
      end
      result
    end

    private

    def guard!
      raise UnprocessableError, 'Choose two different classes.' if @from == @to

      linked = @subject.subject_grades.pluck(:grade_id)
      raise UnprocessableError, "#{@subject.name} is not taught in both classes." unless [@from, @to].all? { |id| linked.include?(id) }
    end

    def sections
      Section.unscoped.where(subject_id: @subject.id, grade_id: @from, archived_at: nil, is_default: false).order(:position, :id)
    end

    def copy_section(source, result)
      target = Section.unscoped.find_by(subject_id: @subject.id, grade_id: @to, name: source.name)
      unless target
        target = Section.create!(subject_id: @subject.id, grade_id: @to, name: source.name, position: next_position(class_sections))
        result.sections += 1
      end
      Chapter.unscoped.where(section_id: source.id, archived_at: nil).order(:position, :id).each do |chapter|
        copy_chapter(chapter, target, result)
      end
    end

    def class_sections
      Section.unscoped.where(subject_id: @subject.id, grade_id: @to)
    end

    def copy_chapter(source, section, result)
      target = Chapter.unscoped.find_by(section_id: section.id, name: source.name)
      unless target
        target = Chapter.create!(section: section, name: source.name, position: next_position(Chapter.unscoped.where(section_id: section.id)))
        result.chapters += 1
      end
      Topic.unscoped.where(chapter_id: source.id, archived_at: nil).order(:position, :id).each do |topic|
        next if Topic.unscoped.exists?(chapter_id: target.id, name: topic.name)

        Topic.create!(chapter: target, name: topic.name, position: next_position(Topic.unscoped.where(chapter_id: target.id)))
        result.topics += 1
      end
    end

    def next_position(scope)
      (scope.maximum(:position) || -1) + 1
    end
  end
end
