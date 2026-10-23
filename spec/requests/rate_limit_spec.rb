require 'rails_helper'

RSpec.describe 'Login rate limit', type: :request do
  around do |example|
    store = Rack::Attack.cache.store
    enabled = Rack::Attack.enabled
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    Rack::Attack.enabled = true
    example.run
  ensure
    Rack::Attack.enabled = enabled
    Rack::Attack.cache.store = store
  end

  it 'answers 429 with a clear message after too many attempts on one username' do
    create(:user, username: 'rl_user', password: 'secret123')

    5.times { post '/api/v1/auth/login', params: { username: 'rl_user', password: 'wrong' } }
    post '/api/v1/auth/login', params: { username: 'rl_user', password: 'secret123' }

    expect(response).to have_http_status(:too_many_requests)
    expect(json[:errors].first).to match(/too many requests/i)
  end
end
