module Users
  # Creates a user (admin, teacher or student) with profile, batch enrollment, teacher links and photo.
  #   Users::Create.call(attrs: { 'role' => 'student', 'name' => 'Asha', ... }, photo: uploaded_file)
  # A password is generated when none is given; the plain value is returned in `generated_password` (only then).
  # sync: false  -> skip Exams::SyncRoster (bulk upload calls it once, after commit).
  # hash_password: false -> dry-run mode, skips the (slow) bcrypt hashing; the caller must roll back.
  class Create < BaseService
    include Writing

    Result = Struct.new(:user, :generated_password, :changeset, keyword_init: true)

    def initialize(attrs:, photo: nil, sync: true, hash_password: true)
      super()
      @attrs = attrs.to_h.stringify_keys
      @photo = photo
      @sync = sync
      @hash_password = hash_password
      @changeset = {}
    end

    def call
      role = @attrs['role'].to_s
      raise UnprocessableError, 'Role must be one of: admin, teacher, student.' unless User.roles.key?(role)

      user = User.new(role: role)
      generated = nil
      ActiveRecord::Base.transaction do
        generated = save_user(user)
        write_role_data(user)
        attach_photo(user)
      end
      sync_roster(user)
      Result.new(user: user, generated_password: generated, changeset: @changeset)
    end

    private

    def save_user(user)
      user.assign_attributes(user_attributes)
      password = @attrs['password'].presence
      raise UnprocessableError, 'Password must be at least 6 characters.' if password && password.length < 6

      generated = password ? nil : PasswordGenerator.call
      if @hash_password
        user.password = password || generated
      else
        user.password_digest = 'dry-run'
      end
      user.save!
      @changeset.merge!(user_changes(user))
      generated
    end

    def write_role_data(user)
      if user.student?
        profile = write_student(user)
        AssignBatch.call(profile: profile, batch: find_batch(@attrs['batch_id']))
        @changeset['student.batch_id'] = [nil, profile.batch_id] if profile.batch_id
      elsif user.teaches?
        replace_teacher_links(user)
      end
    end

    def sync_roster(user)
      Exams::SyncRoster.call(student: user) if @sync && user.student? && user.student_profile&.batch_id
    end
  end
end
