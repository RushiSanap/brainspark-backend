module Users
  # Generates a new password for a user and revokes their sessions. The plain password is returned to the caller once.
  class ResetPassword < BaseService
    Result = Struct.new(:user, :password, :must_change_password, keyword_init: true)

    def initialize(user:, must_change_password: true, password: nil)
      super()
      @user = user
      @must_change_password = must_change_password
      @password = password.presence
    end

    def call
      raise UnprocessableError, 'Password must be at least 6 characters.' if @password && @password.length < 6

      password = @password || PasswordGenerator.call
      ActiveRecord::Base.transaction do
        @user.update!(password: password, must_change_password: @must_change_password, failed_login_attempts: 0, locked_until: nil)
        @user.auth_sessions.active.find_each { |s| s.revoke!('password_reset') }
      end
      Result.new(user: @user, password: password, must_change_password: @must_change_password)
    end
  end
end
