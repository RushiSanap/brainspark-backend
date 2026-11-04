module Users
  # Shared by Users::Create and Users::Update: applies user, student-profile, teacher-link and photo attributes.
  module Writing
    USER_FIELDS = %w[name username email mobile active must_change_password also_teaches].freeze
    PROFILE_FIELDS = %w[roll_number date_of_birth gender parent_name parent_mobile parent_email extra_time_percent notes].freeze
    GENDERS = %w[male female other].freeze
    PHOTO_TYPES = %w[image/jpeg image/png image/webp].freeze
    MAX_PHOTO_BYTES = 5.megabytes
    HIDDEN_CHANGES = %w[password_digest updated_at created_at].freeze

    private

    def attrs_has?(key)
      @attrs.key?(key.to_s)
    end

    def user_attributes
      USER_FIELDS.each_with_object({}) do |key, hash|
        next unless attrs_has?(key)

        value = @attrs[key]
        hash[key] = %w[name username].include?(key) ? value.to_s.strip : value
        hash[key] = value.presence if %w[email mobile].include?(key)
      end
    end

    def profile_attributes
      attributes = PROFILE_FIELDS.each_with_object({}) do |key, hash|
        next unless attrs_has?(key)

        hash[key] = key == 'extra_time_percent' ? @attrs[key].presence || 0 : @attrs[key].presence
      end
      normalize_profile_attributes(attributes)
    end

    def normalize_profile_attributes(attributes)
      attributes['roll_number'] = attributes['roll_number'].to_s.strip.presence if attributes.key?('roll_number')
      attributes['date_of_birth'] = parse_date(attributes['date_of_birth']) if attributes['date_of_birth']
      if attributes['gender']
        gender = attributes['gender'].to_s.strip.downcase
        gender = { 'm' => 'male', 'f' => 'female' }.fetch(gender, gender)
        raise UnprocessableError, "Gender must be one of: #{GENDERS.join(', ')}." unless GENDERS.include?(gender)

        attributes['gender'] = gender
      end
      validate_parent_email(attributes['parent_email'])
      attributes
    end

    def parse_date(value)
      return value if value.is_a?(Date)

      Date.iso8601(value.to_s.strip)
    rescue ArgumentError
      raise UnprocessableError, 'Date of birth must be a valid date (YYYY-MM-DD).'
    end

    def validate_parent_email(value)
      return if value.blank? || value.to_s.match?(URI::MailTo::EMAIL_REGEXP)

      raise UnprocessableError, 'Parent email is not a valid email address.'
    end

    # Returns the Batch for a batch_id (nil when blank). Raises when the batch does not exist.
    def find_batch(value)
      return nil if value.blank?

      Batch.find_by(id: value) || raise(UnprocessableError, 'The selected batch does not exist.')
    end

    def write_student(user)
      profile = user.student_profile || user.build_student_profile
      profile.assign_attributes(profile_attributes)
      profile.save!
      @changeset.merge!(profile.saved_changes.except(*HIDDEN_CHANGES).transform_keys { |k| "student.#{k}" })
      profile
    end

    def replace_teacher_links(user)
      replace_links(user, :subject_ids, Subject, :teacher_subjects, :subject_id, 'subject')
      drop_assignments_of_removed_subjects(user)
    end

    # An admin who stops teaching loses their subjects and class assignments; the admin account stays.
    def clear_teaching(user)
      subjects = user.teacher_subjects.count
      assignments = user.teaching_assignments.count
      return if subjects.zero? && assignments.zero?

      user.teaching_assignments.destroy_all
      user.teacher_subjects.destroy_all
      user.association(:teaching_assignments).reset
      user.association(:teacher_subjects).reset
      @changeset['teacher.cleared'] = [subjects + assignments, 0]
    end

    # A subject taken off a teacher takes its class assignments with it.
    def drop_assignments_of_removed_subjects(user)
      return unless attrs_has?(:subject_ids)

      stale = user.teaching_assignments.where.not(subject_id: user.teacher_subjects.select(:subject_id))
      count = stale.count
      return if count.zero?

      stale.destroy_all
      user.association(:teaching_assignments).reset
      @changeset['teacher.assignments_removed'] = [count, 0]
    end

    def replace_links(user, key, model, association_name, column, label) # rubocop:disable Metrics/ParameterLists
      return unless attrs_has?(key)

      association = user.public_send(association_name)
      ids = Array(@attrs[key.to_s]).compact_blank.map(&:to_i).uniq
      missing = ids - model.unscoped.where(id: ids).pluck(:id)
      raise UnprocessableError, "Unknown #{label} ids: #{missing.join(', ')}." if missing.any?

      current = association.pluck(column)
      return if current.sort == ids.sort

      association.where.not(column => ids).destroy_all
      (ids - current).each { |id| association.create!(column => id) }
      user.association(association_name).reset
      @changeset["teacher.#{key}"] = [current.sort, ids.sort]
    end

    def attach_photo(user)
      return if @photo.blank?

      type = @photo.respond_to?(:content_type) ? @photo.content_type.to_s : ''
      raise UnprocessableError, 'Photo must be a JPEG, PNG or WebP image.' unless PHOTO_TYPES.include?(type)
      raise UnprocessableError, 'Photo must be 5 MB or smaller.' if @photo.size > MAX_PHOTO_BYTES

      user.photo.attach(@photo)
      @changeset['photo'] = [nil, 'uploaded']
    end

    def user_changes(user)
      user.saved_changes.except(*HIDDEN_CHANGES)
    end
  end
end
