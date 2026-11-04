require 'rails_helper'

RSpec.describe 'POST /api/v1/questions/ocr_preview', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:student) { create(:student_user) }
  let(:png) { 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==' }

  def image(type: 'image/png', body: Base64.decode64(png))
    Rack::Test::UploadedFile.new(StringIO.new(body), type, original_filename: 'q.png')
  end

  def post_image(file, as: admin)
    post '/api/v1/questions/ocr_preview', params: { image: file }, headers: auth_headers(as)
  end

  it 'reads the text of an image that is not saved yet and suggests the question text and options' do
    text = "Which gas do plants take in?\n(A) Oxygen\n(B) Carbon dioxide\n(C) Nitrogen\n(D) Helium"
    allow(Ocr::Extractor).to receive(:call).and_return(Ocr::Extractor::Result.new(status: :done, text: text))
    expect { post_image(image) }.not_to change(Question, :count)
    expect(response).to have_http_status(:ok)
    expect(json[:data]).to include(status: 'done', ocr_text: text)
    expect(json[:data][:suggestion][:stem]).to eq('Which gas do plants take in?')
    expect(json[:data][:suggestion][:options].pluck(:label)).to eq(%w[A B C D])
  end

  it 'says so when the reader is not installed or fails, without raising' do
    missing = Ocr::Extractor::Result.new(status: :unavailable, error: 'Tesseract is not installed.')
    allow(Ocr::Extractor).to receive(:call).and_return(missing)
    post_image(image)
    expect(response).to have_http_status(:ok)
    expect(json[:data]).to include(status: 'unavailable', suggestion: nil)
  end

  it 'refuses a file that is not an image' do
    post_image(image(type: 'text/plain', body: 'hello'))
    expect(response).to have_http_status(:unprocessable_content)
  end

  it 'is for staff only' do
    post_image(image, as: student)
    expect(response).to have_http_status(:forbidden)
  end
end
