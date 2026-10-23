module Users
  # Soft-deletes a user: marks them inactive and revokes every session. Users are never hard-deleted.
  class Deactivate < BaseService
    def initialize(user:, actor:)
      super()
      @user = user
      @actor = actor
    end

    def call
      raise UnprocessableError, 'You cannot deactivate your own account.' if @user.id == @actor.id

      was_active = @user.active
      ActiveRecord::Base.transaction do
        @user.update!(active: false)
        @user.auth_sessions.active.find_each { |s| s.revoke!('deactivated') }
      end
      { 'active' => [was_active, false] }
    end
  end
end
