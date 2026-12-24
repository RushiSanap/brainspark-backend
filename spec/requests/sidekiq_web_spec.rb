require 'rails_helper'

RSpec.describe 'Sidekiq web dashboard', type: :request do
  let(:username) { 'ops-admin' }
  let(:password) { 'a-long-test-password' }

  around do |example|
    original = ENV.to_h.slice('SIDEKIQ_WEB_USERNAME', 'SIDEKIQ_WEB_PASSWORD')
    ENV['SIDEKIQ_WEB_USERNAME'] = username
    ENV['SIDEKIQ_WEB_PASSWORD'] = password
    example.run
  ensure
    ENV.delete('SIDEKIQ_WEB_USERNAME')
    ENV.delete('SIDEKIQ_WEB_PASSWORD')
    ENV.update(original)
  end

  def basic_auth(user, pass)
    { 'HTTP_AUTHORIZATION' => ActionController::HttpAuthentication::Basic.encode_credentials(user, pass) }
  end

  it 'refuses requests without credentials' do
    get '/sidekiq'
    expect(response).to have_http_status(:unauthorized)
  end

  it 'refuses wrong credentials' do
    get '/sidekiq', headers: basic_auth(username, 'wrong')
    expect(response).to have_http_status(:unauthorized)
  end

  it 'refuses every request when the credentials are not configured' do
    ENV.delete('SIDEKIQ_WEB_PASSWORD')
    get '/sidekiq', headers: basic_auth(username, password)
    expect(response).to have_http_status(:unauthorized)
  end

  it 'serves the dashboard with the correct credentials' do
    get '/sidekiq', headers: basic_auth(username, password)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Sidekiq')
  end
end
