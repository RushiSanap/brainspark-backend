module Taxonomy
  # Creates or updates a taxonomy item. For a subject it also links and unlinks the classes it is taught in: linking a
  # class gives it a default "General" section, unlinking is only possible while the class holds nothing but that.
  class Save < BaseService
    PARENTS = { Section => [:subject, Subject], Chapter => [:section, Section], Topic => [:chapter, Chapter] }.freeze

    # record: existing record (update) or a new instance (create)
    def initialize(record:, attributes:, grade_ids: nil)
      super()
      @record = record
      @attributes = attributes
      @grade_ids = grade_ids
    end

    def call
      ActiveRecord::Base.transaction do
        @record.assign_attributes(@attributes)
        check_parent!
        assign_position
        @record.save!
        sync_grades!
      end
      @record
    end

    private

    def check_parent!
      key, klass = PARENTS[@record.class]
      return unless key

      parent = @record.public_send(key)
      raise UnprocessableError, "#{klass.model_name.human} is required." unless parent
      raise UnprocessableError, 'Class is required.' if @record.is_a?(Section) && @record.grade_id.blank?
      return unless parent.archived? && @record.new_record?

      raise UnprocessableError,
            "#{parent.name} is archived. Unarchive it before adding items to it."
    end

    def assign_position
      return unless @record.new_record? && (@record.position.nil? || @record.position.zero?)

      @record.position = (Taxonomy::Reorder.siblings_of(@record).maximum(:position) || -1) + 1
    end

    def sync_grades!
      return unless @record.is_a?(Subject) && !@grade_ids.nil?

      ids = Array(@grade_ids).compact_blank.map(&:to_i).uniq
      found = Grade.where(id: ids).pluck(:id)
      raise UnprocessableError, "Unknown class ids: #{(ids - found).join(', ')}." if found.size != ids.size

      current = @record.subject_grades.pluck(:grade_id)
      (current - ids).each { |grade_id| unlink(grade_id) }
      (ids - current).each { |grade_id| link(grade_id) }
      @record.subject_grades.reset
    end

    def link(grade_id)
      @record.subject_grades.create!(grade_id: grade_id)
      section = @record.sections.build(grade_id: grade_id, name: 'General', is_default: true)
      section.position = (Taxonomy::Reorder.siblings_of(section).maximum(:position) || -1) + 1
      section.save!
    end

    def unlink(grade_id)
      sections = Section.unscoped.where(subject_id: @record.id, grade_id: grade_id).to_a
      blocking = sections.reject { |s| s.is_default && s.chapters.none? && s.questions.none? }
      if blocking.any?
        grade = Grade.find(grade_id)
        raise ConflictError, "#{grade.name} still has #{blocking.size} #{'section'.pluralize(blocking.size)} in #{@record.name}. " \
                             'Delete or archive them first, then unlink the class.'
      end

      sections.each(&:destroy!)
      @record.subject_grades.where(grade_id: grade_id).destroy_all
    end
  end
end
