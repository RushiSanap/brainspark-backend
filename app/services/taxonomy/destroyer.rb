module Taxonomy
  # Deletes a taxonomy item only when nothing hangs off it; otherwise raises ConflictError (HTTP 409)
  # telling the caller to archive instead.
  class Destroyer < BaseService
    def initialize(record)
      super()
      @record = record
    end

    def call
      ActiveRecord::Base.transaction do
        guard_questions!
        guard_exams!
        guard_children!
        remove_empty_default_section if @record.is_a?(Subject)
        @record.destroy!
      end
      @record
    end

    private

    def label
      @record.class.model_name.human.downcase
    end

    def guard_questions!
      count = @record.questions.count
      return if count.zero?

      raise ConflictError, "#{@record.name} has #{count} #{'question'.pluralize(count)} and cannot be deleted. #{advice}."
    end

    def advice
      @record.is_a?(TargetExam) ? 'Mark it inactive instead' : 'Archive it instead'
    end

    def guard_exams!
      return unless @record.is_a?(TargetExam) && Exam.exists?(target_exam_id: @record.id)

      raise ConflictError, "#{@record.name} is used by exams and cannot be deleted. Mark it inactive instead."
    end

    def guard_children!
      children = child_relation
      return if children.blank?

      # A subject's empty default "General" section does not count: it is removed with the subject.
      blocking = children.reject { |child| child.try(:is_default) && empty_section?(child) }
      return if blocking.empty?

      child_name = blocking.first.class.model_name.human.downcase.pluralize(blocking.size)
      raise ConflictError,
            "#{@record.name} still has #{blocking.size} #{child_name} and cannot be deleted. " \
            'Archive it instead, or remove the contents first.'
    end

    def child_relation
      case @record
      when Subject then @record.sections.to_a
      when Section then @record.chapters.to_a
      when Chapter then @record.topics.to_a
      end
    end

    def empty_section?(section)
      section.chapters.none? && section.questions.none?
    end

    def remove_empty_default_section
      @record.sections.select(&:is_default).each(&:destroy!)
      @record.sections.reset
    end
  end
end
