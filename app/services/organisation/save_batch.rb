module Organisation
  # Creates or updates a batch and, when `subject_ids` is present, replaces the batch's subjects.
  class SaveBatch < BaseService
    Result = Struct.new(:batch, :changeset, keyword_init: true)
    FIELDS = %w[course_id name batch_type academic_year active starts_on ends_on].freeze

    def initialize(attrs:, batch: Batch.new)
      super()
      @batch = batch
      @attrs = attrs.to_h.stringify_keys
    end

    def call
      changeset = {}
      ActiveRecord::Base.transaction do
        @batch.assign_attributes(@attrs.slice(*FIELDS))
        @batch.batch_type = Course.slug_type(@batch.batch_type).presence || 'standard'
        pick_offered_name!
        @batch.save!
        changeset = @batch.saved_changes.except('updated_at', 'created_at')
        replace_subjects(changeset)
      end
      Result.new(batch: @batch, changeset: changeset)
    end

    private

    # A batch of a class that has batches is one of the names the class offers (matched without regard to case, saved
    # the way the class spells it). An existing batch keeps its name unless the name is being changed.
    def pick_offered_name!
      course = @batch.course
      return unless course&.has_batches && !@batch.default_batch && (@batch.new_record? || @batch.name_changed?)

      label = "#{course.grade.name} at #{course.location.name}"
      raise UnprocessableError, "#{label} has no batch names yet. Add them in the class settings first." if course.batch_names.empty?

      @batch.name = offered_match(course.batch_names, label)
    end

    def offered_match(offered, label)
      offered.find { |n| n.casecmp?(@batch.name.to_s.squish) } ||
        raise(UnprocessableError, "'#{@batch.name}' is not one of the batches of #{label} (#{offered.to_sentence}). " \
                                  'Add it in the class settings first.')
    end

    def replace_subjects(changeset)
      return unless @attrs.key?('subject_ids')

      ids = Organisation.subject_ids!(@attrs['subject_ids'])
      current = @batch.batch_subjects.pluck(:subject_id)
      return if current.sort == ids.sort

      @batch.batch_subjects.where.not(subject_id: ids).destroy_all
      (ids - current).each { |id| @batch.batch_subjects.create!(subject_id: id) }
      changeset['subject_ids'] = [current.sort, ids.sort]
    end
  end
end
