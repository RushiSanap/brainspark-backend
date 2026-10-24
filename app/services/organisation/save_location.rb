module Organisation
  # Creates or updates a location. When `grade_ids` is present the location offers exactly those classes. Offering a class
  # does not set it up: the admin adds it later (Add class), choosing among the offered classes that have none yet. A class
  # can only be taken off the list while its set-up class, if any, has no batches or students (it is then removed too).
  class SaveLocation < BaseService
    Result = Struct.new(:location, :changeset, keyword_init: true)

    def initialize(attrs:, location: Location.new)
      super()
      @location = location
      @attrs = attrs.to_h.stringify_keys
    end

    def call
      changeset = {}
      ActiveRecord::Base.transaction do
        @location.assign_attributes(@attrs.slice('name', 'code', 'city', 'address', 'active'))
        @location.save!
        changeset = @location.saved_changes.except('updated_at', 'created_at')
        sync_classes(changeset)
      end
      Result.new(location: @location.reload, changeset: changeset)
    end

    private

    def sync_classes(changeset)
      return unless @attrs.key?('grade_ids')

      wanted = Array(@attrs['grade_ids']).compact_blank.map(&:to_i).uniq
      unknown = wanted - Grade.unscoped.where(id: wanted).pluck(:id)
      raise UnprocessableError, "Unknown class ids: #{unknown.join(', ')}." if unknown.any?

      current = @location.location_grades.pluck(:grade_id)
      return if current.sort == wanted.sort

      (current - wanted).each { |grade_id| unlink(grade_id) }
      (wanted - current).each { |grade_id| @location.location_grades.create!(grade_id: grade_id) }
      @location.location_grades.reset
      changeset['grade_ids'] = [current.sort, wanted.sort]
    end

    def unlink(grade_id)
      course = @location.courses.includes(:grade).find_by(grade_id: grade_id)
      remove_class(course) if course
      @location.location_grades.where(grade_id: grade_id).destroy_all
    end

    def remove_class(course)
      usage = DestroyGuard.usage(course)
      if usage.any?
        raise UnprocessableError, "#{course.grade.name} at #{@location.name} is in use (#{usage.to_sentence}), " \
                                  'so it cannot be removed from this location.'
      end

      DestroyGuard.call(record: course)
    end
  end
end
