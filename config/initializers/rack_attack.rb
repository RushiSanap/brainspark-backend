class Rack::Attack
  # Brute-force protection on login: 10 attempts per minute per IP, 5 per minute per username.
  throttle('logins/ip', limit: 10, period: 60) do |req|
    req.ip if req.path == '/api/v1/auth/login' && req.post?
  end

  throttle('logins/username', limit: 5, period: 60) do |req|
    if req.path == '/api/v1/auth/login' && req.post?
      body = req.params['username'].to_s.downcase.strip
      body.presence
    end
  end

  self.throttled_responder = lambda do |_request|
    [429, { 'Content-Type' => 'application/json' }, [{ errors: ['Too many requests. Please wait a minute and try again.'] }.to_json]]
  end
end

# On in production (and anywhere ENABLE_RATE_LIMIT=1). Off in development and test so that fast automated browser runs
# are not throttled; the throttle itself is covered by spec/requests/rate_limit_spec.rb.
Rack::Attack.enabled = Rails.env.production? || ENV['ENABLE_RATE_LIMIT'] == '1'
Rails.application.config.middleware.use Rack::Attack
