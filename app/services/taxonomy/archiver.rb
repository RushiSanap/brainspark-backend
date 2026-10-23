module Taxonomy
  # Archive / unarchive a taxonomy item. Idempotent.
  class Archiver < BaseService
    def initialize(record, archive: true)
      super()
      @record = record
      @archive = archive
    end

    def call
      if @archive
        @record.update!(archived_at: @record.archived_at || Time.current)
      else
        guard_parent!
        @record.update!(archived_at: nil)
      end
      @record
    end

    private

    def guard_parent!
      parent = case @record
               when Section then @record.subject
               when Chapter then @record.section
               when Topic then @record.chapter
               end
      return unless parent&.archived?

      raise UnprocessableError, "Unarchive #{parent.name} first."
    end
  end
end
