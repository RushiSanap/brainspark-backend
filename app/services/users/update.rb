module Users
  # Updates a user. Only keys present in `attrs` are touched. Changing a student's batch keeps enrollment history.
  # Teacher `subject_ids` (when present) replace the existing subjects; classes are assigned separately (teaching assignments). The role never changes.
  class Update < BaseService
    include Writing

    Result = Struct.new(:user, :changeset, :batch_changed, keyword_init: true)

    def initialize(user:, attrs:, photo: nil, remove_photo: false)
      super()
      @user = user
      @attrs = attrs.to_h.stringify_keys
      @photo = photo
      @remove_photo = remove_photo
      @changeset = {}
    end

    def call
      raise UnprocessableError, 'The role of an existing user cannot be changed.' if attrs_has?('role') && @attrs['role'].to_s != @user.role

      batch_changed = false
      ActiveRecord::Base.transaction do
        save_user
        batch_changed = write_role_data
        remove_current_photo
        attach_photo(@user)
      end
      Exams::SyncRoster.call(student: @user) if batch_changed
      Result.new(user: @user.reload, changeset: @changeset, batch_changed: batch_changed)
    end

    private

    def save_user
      @user.assign_attributes(user_attributes)
      @user.save!
      @changeset.merge!(user_changes(@user))
    end

    def write_role_data
      if @user.student?
        profile = write_student(@user)
        return false unless attrs_has?('batch_id')

        previous = profile.batch_id
        changed = AssignBatch.call(profile: profile, batch: find_batch(@attrs['batch_id']))
        @changeset['student.batch_id'] = [previous, profile.batch_id] if changed
        changed
      else
        write_teaching
        false
      end
    end

    # Subjects of a teacher (or of an admin who also teaches); an admin who stops teaching loses them
    def write_teaching
      if @user.teaches? then replace_teacher_links(@user)
      elsif @user.admin? then clear_teaching(@user)
      end
    end

    def remove_current_photo
      return unless @remove_photo && @user.photo.attached?

      @user.photo.purge
      @changeset['photo'] = ['uploaded', nil]
    end
  end
end
