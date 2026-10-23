require 'rails_helper'

# "Preview as student" must work for a question with reference images, and must never leak the answer key
# into the student payload.
RSpec.describe 'GET /api/v1/questions/:id/preview', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:question) { create(:question, :ready) }

  before do
    version = question.current_version
    version.question_image.attach(tiny_png_upload('main.png'))
    version.reference_images.attach(tiny_png_upload('diagram.png'))
  end

  it 'renders the student view with signed image URLs, including reference images' do
    get "/api/v1/questions/#{question.id}/preview", headers: auth_headers(admin)

    expect(response).to have_http_status(:ok)
    data = json[:data]
    expect(data[:question_image_url]).to include('/rails/active_storage/')
    expect(data[:reference_image_urls].size).to eq(1)
    expect(data[:reference_image_urls].first).to include('/rails/active_storage/')
    expect(data).not_to have_key(:correct_options)
    expect(json[:answer_key]).to have_key(:correct_options)
  end

  it 'is refused for students' do
    get "/api/v1/questions/#{question.id}/preview", headers: auth_headers(create(:user, :student))
    expect(response).to have_http_status(:forbidden)
  end
end
