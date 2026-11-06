require 'rails_helper'

RSpec.describe 'Bulk upload history', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:other) { create(:user, :teacher) }
  let(:topic) { create(:topic) }

  def make_upload(user, kind: 'template', created_at: Time.current, status: 'imported', count: 2)
    token = SecureRandom.alphanumeric(10).downcase
    questions = Array.new(count) { create(:question, topic: topic, status: status, created_by: user, tags: ["batch:#{token}"]) }
    result = questions.each_with_index.map { |q, i| { row: i + 2, question_id: q.id, code: q.code, topic_path: 'A › B', image: 'q.png' } }
    upload = QuestionUpload.create!(user: user, token: token, kind: kind, total_rows: count, created_count: count, created_at: created_at,
                                    result: result)
    upload.sheet.attach(io: StringIO.new("a,b\n"), filename: 'sheet.csv', content_type: 'text/csv') if kind == 'template'
    upload.images_zip.attach(io: StringIO.new('zip'), filename: 'images.zip', content_type: 'application/zip') if kind == 'template'
    upload
  end

  it 'lists a teacher only their own uploads, newest first, with what is left to review' do
    mine = make_upload(teacher)
    old = make_upload(teacher, created_at: 10.days.ago)
    make_upload(other)
    get '/api/v1/question_uploads', headers: auth_headers(teacher)
    expect(json[:data].pluck(:id)).to eq([mine.id, old.id])
    expect(json[:data].first).to include(kind: 'template', sheet_filename: 'sheet.csv', images_zip_filename: 'images.zip', total_rows: 2,
                                         created_count: 2, awaiting_count: 2)
    expect(json[:data].first[:uploaded_by]).to include(id: teacher.id, email: teacher.email)
    expect(json[:meta]).to include(past_week: 1, recent_to_review: 1)
  end

  it 'splits Recent (last 7 days) from History (everything)' do
    fresh = make_upload(teacher)
    make_upload(teacher, created_at: 9.days.ago)
    get '/api/v1/question_uploads', params: { tab: 'recent' }, headers: auth_headers(teacher)
    expect(json[:data].pluck(:id)).to eq([fresh.id])
    get '/api/v1/question_uploads', params: { tab: 'history' }, headers: auth_headers(teacher)
    expect(json[:data].size).to eq(2)
  end

  it 'counts what is still awaiting a decision: held-back rows, or drafts for screenshots' do
    upload = make_upload(teacher)
    upload.questions.first.update!(status: 'draft')
    shots = make_upload(teacher, kind: 'screenshots', status: 'draft')
    shots.questions.first.update!(status: 'ready')
    get '/api/v1/question_uploads', headers: auth_headers(teacher)
    by_id = json[:data].index_by { |u| u[:id] }
    expect(by_id[upload.id][:awaiting_count]).to eq(1)
    expect(by_id[shots.id]).to include(kind: 'screenshots', awaiting_count: 1, sheet_filename: nil)
  end

  it 'shows an admin everyone, and can narrow to one person' do
    a = make_upload(teacher)
    b = make_upload(other)
    get '/api/v1/question_uploads', headers: auth_headers(admin)
    expect(json[:data].pluck(:id)).to contain_exactly(a.id, b.id)
    get '/api/v1/question_uploads', params: { user_id: other.id }, headers: auth_headers(admin)
    expect(json[:data].pluck(:id)).to eq([b.id])
    get '/api/v1/question_uploads', params: { user_id: other.id }, headers: auth_headers(teacher)
    expect(json[:data].pluck(:id)).to eq([a.id])
  end

  it 'downloads the sheet, the ZIP and a report, for the owner and admins only' do
    upload = make_upload(teacher)
    get "/api/v1/question_uploads/#{upload.id}/sheet", headers: auth_headers(teacher)
    expect(response.body).to eq("a,b\n")
    expect(response.headers['Content-Disposition']).to include('sheet.csv')
    get "/api/v1/question_uploads/#{upload.id}/images", headers: auth_headers(admin)
    expect(response.body).to eq('zip')
    get "/api/v1/question_uploads/#{upload.id}/report", headers: auth_headers(teacher)
    lines = CSV.parse(response.body)
    expect(lines.first).to eq(['Sheet row', 'Question code', 'Topic', 'Image', 'Status now'])
    expect(lines[1]).to eq(['2', upload.result.first['code'], 'A › B', 'q.png', 'Awaiting review'])

    get "/api/v1/question_uploads/#{upload.id}/sheet", headers: auth_headers(other)
    expect(response).to have_http_status(:not_found)
    get '/api/v1/question_uploads', headers: auth_headers(create(:user, :student))
    expect(response).to have_http_status(:forbidden)
  end

  it 'also records a screenshot upload, and reports it' do
    teacher.teacher_subjects.create!(subject: topic.chapter.section.subject)
    post '/api/v1/questions/bulk_upload', params: { files: [tiny_png_upload('a.png')], topic_id: topic.id }, headers: auth_headers(teacher)
    expect(response).to have_http_status(:created)
    upload = QuestionUpload.last
    expect(upload).to have_attributes(kind: 'screenshots', total_rows: 1, user_id: teacher.id, token: json[:data][:upload_batch])
    get "/api/v1/question_uploads/#{upload.id}/report", headers: auth_headers(teacher)
    expect(CSV.parse(response.body)[1]).to include('a.png', 'Draft')
  end
end
