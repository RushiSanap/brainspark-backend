require 'rails_helper'

RSpec.describe 'Question bank PDF', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:headers) { auth_headers(admin) }
  let(:topic) { create(:topic) }
  let(:exam) { create(:target_exam) }
  let!(:question) do
    attrs = { topic_id: topic.id, target_exam_ids: [exam.id], correct_options: ['A'], question_text: 'Stem',
              question_image: tiny_png_upload }
    Questions::Create.call(user: admin, attrs: attrs)
  end

  it 'returns the PDF of the chosen questions at once, as a file' do
    post '/api/v1/questions/bank_pdf', params: { ids: [question.id], summary: 'Mathematics' }, headers: headers

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq('application/pdf')
    expect(response.headers['Content-Disposition']).to include('attachment')
    expect(response.body).to start_with('%PDF')
  end

  it 'asks for at least one question' do
    post '/api/v1/questions/bank_pdf', params: { ids: [] }, headers: headers
    expect(response).to have_http_status(422)
  end
end
