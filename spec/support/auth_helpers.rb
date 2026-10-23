module AuthHelpers
  # Returns request headers carrying a fresh bearer token for the user.
  def auth_headers(user)
    _session, token = AuthSession.issue!(user)
    { 'Authorization' => "Bearer #{token}" }
  end

  def json
    JSON.parse(response.body, symbolize_names: true)
  end
end

RSpec.configure do |config|
  config.include AuthHelpers, type: :request
end
