module Organisation
  # Creates or updates a location. When `grade_ids` is present the location offers exactly those classes: new ones are
  # created as classes of the location, and a class can only be removed while it has no batches or students.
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

      current = @location.courses.includes(:grade).index_by(&:grade_id)
      return if current.keys.sort == wanted.sort

      (current.keys - wanted).each { |grade_id| unlink(current[grade_id]) }
      (wanted - current.keys).each { |grade_id| SaveCourse.call(attrs: { location_id: @location.id, grade_id: grade_id }) }
      changeset['grade_ids'] = [current.keys.sort, wanted.sort]
    end

    def unlink(course)
      usage = DestroyGuard.usage(course)
      if usage.any?
        raise UnprocessableError, "#{course.grade.name} at #{@location.name} is in use (#{usage.to_sentence}), " \
                                  'so it cannot be removed from this location.'
      end

      DestroyGuard.call(record: course)
    end
  end
end
