require 'rails_helper'

# Push tokens: the Android app registers its FCM token after sign-in.
RSpec.describe 'Student device tokens', type: :request do
  let(:batch) { create(:batch) }
  let(:student) { create(:eng_student, batch: batch) }
  let(:other) { create(:eng_student, batch: batch) }

  def post_as(user, body)
    post '/api/v1/student/devices', params: body, headers: auth_headers(user), as: :json
  end

  it 'stores the token for the signed-in student (201)' do
    post_as student, token: 'fcm-token-1', platform: 'android'
    expect(response).to have_http_status(:created)
    expect(json[:data]).to include(platform: 'android')
    expect(DeviceToken.where(user: student, token: 'fcm-token-1').count).to eq(1)
  end

  it 'refreshes a token sent again instead of duplicating it (200)' do
    post_as student, token: 'fcm-token-1', platform: 'android'
    post_as student, token: 'fcm-token-1', platform: 'android'
    expect(response).to have_http_status(:ok)
    expect(DeviceToken.where(token: 'fcm-token-1').count).to eq(1)
  end

  it 'moves a token from another account to the student who signed in on that phone' do
    post_as other, token: 'shared-phone', platform: 'android'
    post_as student, token: 'shared-phone', platform: 'android'
    expect(DeviceToken.find_by(token: 'shared-phone').user).to eq(student)
  end

  it 'rejects an unknown platform (422)' do
    post_as student, token: 'fcm-token-2', platform: 'ios-ish'
    expect(response).to have_http_status(:unprocessable_content)
    expect(DeviceToken.where(token: 'fcm-token-2')).to be_empty
  end

  it 'needs a signed-in student' do
    post '/api/v1/student/devices', params: { token: 'x', platform: 'android' }, as: :json
    expect(response).to have_http_status(:unauthorized)
  end
end
