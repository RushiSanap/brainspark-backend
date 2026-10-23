module Auth
  # Verifies credentials, applies lock-out and single-session rules, and issues a session token.
  class LoginService < BaseService
    MAX_FAILED_ATTEMPTS = 5
    LOCK_DURATION = 15.minutes

    Result = Struct.new(:user, :session, :token, keyword_init: true)

    def initialize(username:, password:, request: nil)
      @username = username.to_s
      @password = password.to_s
      @request = request
    end

    def call
      user = User.find_by_username(@username)
      raise UnprocessableError, 'Invalid username or password.' if user.nil?
      raise ExamRuleError.new('Your account is inactive. Please contact the centre.', code: 'inactive') unless user.active?

      if user.locked?
        raise ExamRuleError.new("Too many failed attempts. Try again after #{user.locked_until.strftime('%H:%M')}.", code: 'locked')
      end

      unless user.authenticate(@password)
        register_failure(user)
        raise UnprocessableError, 'Invalid username or password.'
      end

      enforce_single_session!(user) if user.student?
      user.update_columns(failed_login_attempts: 0, locked_until: nil, last_login_at: Time.current)
      session, token = AuthSession.issue!(user, ip: @request&.remote_ip, user_agent: @request&.user_agent)
      AuditLog.record!(actor: user, action: 'auth.login', auditable: user, request: @request)
      Result.new(user: user, session: session, token: token)
    end

    private

    def register_failure(user)
      attempts = user.failed_login_attempts + 1
      attrs = { failed_login_attempts: attempts }
      attrs[:locked_until] = LOCK_DURATION.from_now if attempts >= MAX_FAILED_ATTEMPTS
      user.update_columns(attrs)
      AuditLog.record!(actor: nil, action: 'auth.login_failed', auditable: user, request: @request, metadata: { attempts: attempts })
    end

    # One active session per student. By default a new login replaces the old one;
    # with STUDENT_SESSION_POLICY=block_during_exam a login is refused while an exam is live on another device.
    def enforce_single_session!(user)
      active = user.auth_sessions.active.to_a
      return if active.empty?

      if ENV['STUDENT_SESSION_POLICY'] == 'block_during_exam' && live_attempt_on_other_device?(user, active)
        raise ExamRuleError.new('You are already writing an exam on another device.', code: 'parallel_login')
      end

      active.each { |s| s.revoke!('replaced_by_new_login') }
      log_replacement(user)
    end

    def live_attempt_on_other_device?(user, sessions)
      Attempt.open_attempts.where(student_id: user.id, auth_session_id: sessions.map(&:id))
             .where('last_heartbeat_at > ?', 60.seconds.ago).exists?
    end

    def log_replacement(user)
      Attempt.open_attempts.where(student_id: user.id).find_each do |attempt|
        attempt.events.create!(kind: 'session_replaced', ip_address: @request&.remote_ip, user_agent: @request&.user_agent.to_s.first(255))
      end
    end
  end
end
