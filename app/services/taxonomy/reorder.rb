module Taxonomy
  # Sets `position` for the given ids (in order) within their shared parent. Siblings not listed keep their
  # relative order after the listed ones.
  class Reorder < BaseService
    # Sections are ordered inside a subject's class; the others inside a single parent.
    PARENT_KEYS = {
      Subject => [], TargetExam => [], Section => %i[subject_id grade_id], Chapter => [:section_id], Topic => [:chapter_id]
    }.freeze

    # The sibling records of `record` (itself included).
    def self.siblings_of(record)
      PARENT_KEYS.fetch(record.class).reduce(record.class.unscoped) { |rel, key| rel.where(key => record[key]) }
    end

    def initialize(model:, ids:)
      super()
      @model = model
      @ids = Array(ids).map(&:to_i).uniq
    end

    def call
      raise UnprocessableError, 'ids must be a non-empty list.' if @ids.empty?

      records = @model.unscoped.where(id: @ids).to_a
      raise UnprocessableError, 'Some of the ids do not exist.' if records.size != @ids.size

      keys = PARENT_KEYS.fetch(@model)
      same_parent = records.map { |r| keys.map { |k| r[k] } }.uniq.size <= 1
      raise UnprocessableError, 'All items must belong to the same parent.' if keys.any? && !same_parent

      siblings = self.class.siblings_of(records.first)
      rest = siblings.order(:position, :id).pluck(:id) - @ids
      apply(@ids + rest)
      siblings.order(:position, :id).to_a
    end

    private

    def apply(order)
      @model.transaction do
        order.each_with_index { |id, index| @model.unscoped.where(id: id).update_all(position: index, updated_at: Time.current) } # rubocop:disable Rails/SkipsModelValidations
      end
    end
  end
end
