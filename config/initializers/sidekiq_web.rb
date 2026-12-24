require 'rack/session'
require 'sidekiq/web'
require 'sidekiq/cron/web'

# The Sidekiq dashboard is mounted at /sidekiq. It's an admin tool, so it's protected
# with HTTP Basic Auth using SIDEKIQ_WEB_USERNAME and SIDEKIQ_WEB_PASSWORD. If either
# variable is unset, every request is refused.
#
# This is an API-only app, so the dashboard needs its own cookie session (it uses one for CSRF).
Sidekiq::Web.use Rack::Session::Cookie,
                 key: '_brainspark_sidekiq',
                 secret: Rails.application.secret_key_base,
                 same_site: :strict,
                 secure: Rails.env.production?

Sidekiq::Web.use Rack::Auth::Basic, 'Sidekiq' do |username, password|
  expected_user = ENV['SIDEKIQ_WEB_USERNAME'].to_s
  expected_password = ENV['SIDEKIQ_WEB_PASSWORD'].to_s
  next false if expected_user.empty? || expected_password.empty?

  # Compare both fields without short-circuiting, so timing doesn't reveal which one was wrong.
  user_ok = ActiveSupport::SecurityUtils.secure_compare(username.to_s, expected_user)
  password_ok = ActiveSupport::SecurityUtils.secure_compare(password.to_s, expected_password)
  user_ok & password_ok
end
