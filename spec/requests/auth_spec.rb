require 'rails_helper'

RSpec.describe 'Auth', type: :request do
  let!(:user) { create(:user, :admin, username: 'asha', password: 'secret123') }

  it 'logs in with valid credentials and returns a token' do
    post '/api/v1/auth/login', params: { username: 'ASHA', password: 'secret123' }
    expect(response).to have_http_status(:ok)
    expect(json[:data][:token]).to be_present
    expect(json[:data][:user][:role]).to eq('admin')
  end

  it 'rejects a wrong password and locks after repeated failures' do
    5.times { post '/api/v1/auth/login', params: { username: 'asha', password: 'nope' } }
    expect(response).to have_http_status(:unprocessable_entity)
    post '/api/v1/auth/login', params: { username: 'asha', password: 'secret123' }
    expect(response).to have_http_status(:forbidden)
    expect(json[:code]).to eq('locked')
  end

  it 'requires a token for protected endpoints' do
    get '/api/v1/auth/me'
    expect(response).to have_http_status(:unauthorized)
  end

  it 'replaces the previous session when a student logs in again' do
    student = create(:user, :student, username: 'stu1', password: 'secret123')
    post '/api/v1/auth/login', params: { username: 'stu1', password: 'secret123' }
    first = json[:data][:token]
    post '/api/v1/auth/login', params: { username: 'stu1', password: 'secret123' }
    get '/api/v1/auth/me', headers: { 'Authorization' => "Bearer #{first}" }
    expect(response).to have_http_status(:unauthorized)
    expect(student.auth_sessions.active.count).to eq(1)
  end

  it 'logs out' do
    headers = auth_headers(user)
    delete '/api/v1/auth/logout', headers: headers
    expect(response).to have_http_status(:no_content)
    get '/api/v1/auth/me', headers: headers
    expect(response).to have_http_status(:unauthorized)
  end
end
