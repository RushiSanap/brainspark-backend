module Organisation
  # Creates or updates a class at a location (a Course): its settings (has batches / batch types), and, for a class
  # without batches, its subjects. A class without batches owns one hidden default batch so students, exams and
  # reports work as they do everywhere else; this service creates, converts and removes it as the settings change.
  class SaveCourse < BaseService
    Result = Struct.new(:course, :changeset, keyword_init: true)
    DEFAULT_BATCH_NAME = 'All students'.freeze

    def initialize(attrs:, course: Course.new)
      super()
      @course = course
      @attrs = attrs.to_h.stringify_keys
    end

    def call
      changeset = {}
      ActiveRecord::Base.transaction do
        guard_move!
        apply_settings!
        @course.save!
        changeset = @course.saved_changes.except('updated_at', 'created_at')
        sync_default_batch
        replace_subjects(changeset)
        sync_default_batch_subjects
      end
      Result.new(course: @course.reload, changeset: changeset)
    end

    private

    def label
      "#{@course.grade&.name} at #{@course.location&.name}"
    end

    # Batches belong to the class at a location, so a class with batches cannot be moved elsewhere.
    def guard_move!
      return unless @course.persisted? && @course.batches.exists?

      moved = %w[location_id grade_id].any? { |k| @attrs.key?(k) && @attrs[k].to_i != @course[k] }
      raise UnprocessableError, "#{label} already has batches or students, so its location and class cannot be changed." if moved
    end

    def apply_settings!
      @course.assign_attributes(@attrs.slice('name', 'description', 'active', 'location_id', 'grade_id'))
      # a class starts without batches unless the request says otherwise
      has_batches = cast(@attrs['has_batches'], @course.new_record? ? false : @course.has_batches)
      has_types = has_batches && cast(@attrs['has_batch_types'], @course.has_batch_types)
      types = has_types ? requested_types : []
      names = has_batches ? requested_names : []
      guard_batches_off!(has_batches)
      guard_types!(has_types, types)
      guard_names!(has_batches, names)
      @course.assign_attributes(has_batches: has_batches, has_batch_types: has_types, batch_types: types, batch_names: names)
    end

    def requested_names
      raw = @attrs.key?('batch_names') ? Array(@attrs['batch_names']) : @course.batch_names
      raw.map { |n| n.to_s.squish }.compact_blank.uniq(&:downcase)
    end

    def requested_types
      raw = @attrs.key?('batch_types') ? Array(@attrs['batch_types']) : @course.batch_types
      raw.map { |t| Course.slug_type(t) }.compact_blank.uniq
    end

    def guard_batches_off!(has_batches)
      return if has_batches || !@course.persisted?

      count = @course.named_batches.count
      return if count.zero?

      noun = count == 1 ? '1 batch' : "#{count} batches"
      raise UnprocessableError, "#{label} still has #{noun}. Move or delete them before turning batches off."
    end

    # A class that has batches must say which ones it offers (checked when the request sets the class's shape), and a
    # name cannot be removed while a batch still has it.
    def guard_names!(has_batches, names)
      return unless has_batches

      shape_given = @attrs.key?('has_batches') || @attrs.key?('batch_names')
      raise UnprocessableError, "Choose at least one batch for #{label}, or turn batches off." if names.empty? && shape_given
      return unless @course.persisted?

      missing = @course.named_batches.distinct.pluck(:name) - names
      return if missing.empty?

      raise UnprocessableError, "#{label} still has batches named #{missing.to_sentence}. Move or delete them before removing the name."
    end

    # A type cannot be removed (or batch types turned off) while a batch still uses it.
    def guard_types!(has_types, types)
      return unless @course.persisted?

      in_use = @course.named_batches.distinct.pluck(:batch_type)
      allowed = has_types ? types : ['standard']
      missing = in_use - allowed
      return if missing.empty?

      raise UnprocessableError, "#{label} still has batches of type #{missing.map(&:humanize).to_sentence}. Move or delete them first."
    end

    def sync_default_batch
      default = @course.default_batch
      if @course.has_batches
        retire_default(default) if default
      else
        default || create_default_batch
      end
    end

    def create_default_batch
      @course.batches.create!(name: DEFAULT_BATCH_NAME, default_batch: true, active: @course.active,
                              academic_year: Batch.current_academic_year)
    end

    # Turning batches on: the hidden batch is removed if empty, otherwise it becomes an ordinary batch the admin can rename.
    def retire_default(batch)
      if batch.student_profiles.exists? || batch.batch_enrollments.exists?
        batch.update!(default_batch: false)
        @course.update!(batch_names: (@course.batch_names + [batch.name]).uniq(&:downcase)) # it is now one of the class's batches
      else
        batch.destroy!
      end
    end

    def replace_subjects(changeset)
      return unless @attrs.key?('subject_ids') && !@course.has_batches

      ids = Organisation.subject_ids!(@attrs['subject_ids'])
      current = @course.course_subjects.pluck(:subject_id)
      return if current.sort == ids.sort

      @course.course_subjects.where.not(subject_id: ids).destroy_all
      (ids - current).each { |id| @course.course_subjects.create!(subject_id: id) }
      changeset['subject_ids'] = [current.sort, ids.sort]
    end

    def sync_default_batch_subjects
      return if @course.has_batches

      default = @course.default_batch
      ids = @course.course_subjects.pluck(:subject_id)
      return if default.nil? || default.batch_subjects.pluck(:subject_id).sort == ids.sort

      default.batch_subjects.where.not(subject_id: ids).destroy_all
      (ids - default.batch_subjects.pluck(:subject_id)).each { |id| default.batch_subjects.create!(subject_id: id) }
    end

    def cast(value, fallback)
      value.nil? ? fallback : ActiveModel::Type::Boolean.new.cast(value)
    end
  end
end
