# rubocop:disable RSpec/MultipleMemoizedHelpers, Layout/LineLength
require 'rails_helper'
require 'zip'

RSpec.describe 'Question downloads', type: :request do
  include ActiveJob::TestHelper

  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:other) { create(:user, :teacher) }
  let(:subject_record) { create(:subject, name: 'Biology') }
  let(:grade) { Grade.find_by(level: 11) || create(:grade, level: 11, name: 'Class 11') }
  let(:section) { create(:section, name: 'Botany', subject: subject_record, grade: grade) }
  let(:chapter) { create(:chapter, name: 'Plant kingdom', section: section) }
  let(:topic) { create(:topic, name: 'Algae', chapter: chapter) }
  let(:neet) { create(:target_exam, name: 'NEET') }
  let(:with_image) do
    make_question(question_image: tiny_png_upload('a.png'), question_text: 'Look at the picture', option_mode: 'in_image', options: nil, status: 'ready')
  end

  before do
    make_question
    with_image
    make_question(answer_type: 'numerical', numeric_answer: 5, correct_options: nil, option_mode: nil, options: nil, question_text: 'Compute x', status: 'ready')
  end

  def make_question(**attrs)
    Questions::Create.call(user: admin, attrs: { topic_id: topic.id, target_exam_ids: [neet.id], difficulty: 'easy', answer_type: 'single', option_mode: 'separate',
                                                 option_count: 4, question_text: 'Which is an alga?', correct_options: ['B'], tags: ['pyq'], source: 'NEET 2023', year: 2023,
                                                 options: %w[Agaricus Gelidium Funaria Pinus].each_with_index.map { |t, i| { label: (65 + i).chr, body_text: t, position: i } } }.merge(attrs),
                           enqueue_ocr: false)
  end

  def request_download(kind: 'template', filters: {}, as: admin, **extra)
    post '/api/v1/question_downloads', params: { kind: kind, filters: filters }.merge(extra), headers: auth_headers(as), as: :json
  end

  def unzip(data)
    Zip::File.open_buffer(StringIO.new(data)).to_h { |entry| [entry.name, entry.get_input_stream.read] }
  end

  it 'makes the spreadsheet + images ZIP in the background and lists it as ready' do
    perform_enqueued_jobs { request_download(filters: { status: ['ready'] }) }
    expect(response).to have_http_status(:created)
    id = json[:data][:id]
    get '/api/v1/question_downloads', headers: auth_headers(admin)
    row = json[:data].first
    expect(row).to include(id: id, kind: 'template', status: 'ready', question_count: 2, summary: 'Ready · every subject')
    expect(row[:filename]).to match(/\Aquestions-ready-every-subject-\d{4}-\d{2}-\d{2}\.zip\z/)
    expect(row[:expires_at]).to be_present

    get "/api/v1/question_downloads/#{id}/file", headers: auth_headers(admin)
    expect(response).to have_http_status(:ok)
    parts = unzip(response.body)
    expect(parts.keys).to contain_exactly('questions.xlsx', 'images.zip')
    expect(unzip(parts['images.zip']).keys).to eq(["#{with_image.code}.#{with_image.current_version.question_image.blob.filename.extension}"])
  end

  it 'writes the template columns, so the file can be uploaded again as it is' do
    perform_enqueued_jobs { request_download }
    download = QuestionDownload.last
    parts = unzip(download.file.download)
    Tempfile.create(['export', '.xlsx'], binmode: true) do |tmp|
      tmp.write(parts['questions.xlsx'])
      tmp.flush
      sheet = Roo::Excelx.new(tmp.path).sheet(0)
      expect(sheet.row(1)).to eq(Questions::BulkTemplate::HEADERS)
      rows = (2..sheet.last_row).map { |r| Questions::BulkTemplate::HEADERS.zip(sheet.row(r).map(&:to_s)).to_h }
      first = rows.find { |r| r['question_text'] == 'Which is an alga?' }
      expect(first).to include('subject' => 'Biology', 'class' => 'Class 11', 'section' => 'Botany', 'chapter' => 'Plant kingdom', 'topic' => 'Algae',
                               'answer_type' => 'single', 'option_b' => 'Gelidium', 'correct_answer' => 'B', 'difficulty' => 'easy', 'target_exams' => 'NEET',
                               'source' => 'NEET 2023', 'year' => '2023', 'tags' => 'pyq')
      expect(rows.find { |r| r['question_text'] == 'Compute x' }).to include('answer_type' => 'numerical', 'correct_answer' => '5')
      expect(rows.find { |r| r['question_text'] == 'Look at the picture' }['image_file']).to eq("#{with_image.code}.#{with_image.current_version.question_image.blob.filename.extension}")

      # the round trip: the sheet and the images ZIP pass the upload check unchanged
      sheet_file = Rack::Test::UploadedFile.new(tmp.path, 'application/octet-stream', true, original_filename: 'questions.xlsx')
      zip_tmp = Tempfile.new(['images', '.zip'], binmode: true)
      zip_tmp.write(parts['images.zip'])
      zip_tmp.flush
      zip_file = Rack::Test::UploadedFile.new(zip_tmp.path, 'application/zip', true, original_filename: 'images.zip')
      result = Questions::TemplateImport.call(user: admin, file: sheet_file, images_zip: zip_file, dry_run: true)
      expect(result.row_errors).to eq([])
      expect(result.total_rows).to eq(3)
    end
  end

  it 'makes a PDF as students see it, with the answer under each question unless it is turned off' do
    perform_enqueued_jobs { request_download(kind: 'pdf') }
    download = QuestionDownload.last
    expect(download.error).to be_nil
    pdf = download.file.download
    expect(pdf).to start_with('%PDF')
    expect(download.filename).to end_with('.pdf')
    expect(download.include_answer_key).to be(true)
    with_answers = pdf.bytesize

    perform_enqueued_jobs { request_download(kind: 'pdf', include_answer_key: false) }
    expect(QuestionDownload.last.include_answer_key).to be(false)
    expect(QuestionDownload.last.file.download.bytesize).to be < with_answers
    expect(QuestionDownload.last.file.download.b).not_to include('Answer key')
  end

  it 'refuses nothing-to-download and more than 500 questions' do
    request_download(filters: { status: ['needs_review'] })
    expect(response).to have_http_status(:unprocessable_content)
    expect(json[:errors].first).to include('no questions')

    stub_const('QuestionDownload::MAX_QUESTIONS', 2)
    request_download
    expect(response).to have_http_status(:unprocessable_content)
    expect(json[:errors].first).to include('at most 2 questions')
    request_download(kind: 'zip')
    expect(json[:errors].first).to include('kind must be')
  end

  it 'gives a teacher only their own subjects, and never held-back questions' do
    teacher.teacher_subjects.create!(subject: create(:subject, name: 'Physics'))
    request_download(as: teacher)
    expect(response).to have_http_status(:unprocessable_content) # nothing of theirs

    teacher.teacher_subjects.create!(subject: subject_record)
    make_question(created_by: admin).update!(status: 'imported')
    perform_enqueued_jobs { request_download(as: teacher) }
    expect(QuestionDownload.last.question_count).to eq(3)
  end

  it 'remembers the filters in a readable summary' do
    request_download(filters: { status: ['ready'], subject_id: subject_record.id, difficulty: ['easy'] })
    expect(json[:data][:summary]).to eq('Ready · Biology · 1 other filter')
  end

  it 'shows a teacher only their own downloads, an admin everyone\'s, and refuses the file to anyone else' do
    teacher.teacher_subjects.create!(subject: subject_record)
    other.teacher_subjects.create!(subject: subject_record)
    perform_enqueued_jobs do
      request_download(as: teacher)
      request_download(as: other)
    end
    mine = QuestionDownload.find_by(user_id: teacher.id)
    get '/api/v1/question_downloads', headers: auth_headers(teacher)
    expect(json[:data].pluck(:id)).to eq([mine.id])
    expect(json[:data].first[:created_by]).to include(id: teacher.id, email: teacher.email)
    get '/api/v1/question_downloads', headers: auth_headers(admin)
    expect(json[:data].size).to eq(2)
    get '/api/v1/question_downloads', params: { user_id: other.id }, headers: auth_headers(admin)
    expect(json[:data].pluck(:id)).to eq([QuestionDownload.find_by(user_id: other.id).id])

    get "/api/v1/question_downloads/#{mine.id}/file", headers: auth_headers(other)
    expect(response).to have_http_status(:not_found)
    get '/api/v1/question_downloads', headers: auth_headers(create(:user, :student))
    expect(response).to have_http_status(:forbidden)
  end

  it 'records a failure and lets it be tried again' do
    allow(Questions::TemplateExport).to receive(:call).and_raise('boom')
    perform_enqueued_jobs { request_download }
    download = QuestionDownload.last
    expect(download).to have_attributes(status: 'failed', error: 'boom')
    get "/api/v1/question_downloads/#{download.id}/file", headers: auth_headers(admin)
    expect(response).to have_http_status(:not_found)

    allow(Questions::TemplateExport).to receive(:call).and_call_original
    perform_enqueued_jobs { post "/api/v1/question_downloads/#{download.id}/retry", headers: auth_headers(admin) }
    expect(download.reload.status).to eq('ready')
    post "/api/v1/question_downloads/#{download.id}/retry", headers: auth_headers(admin)
    expect(response).to have_http_status(:conflict)
  end

  it 'removes files after 30 days and offers to create them again' do
    perform_enqueued_jobs { request_download }
    download = QuestionDownload.last
    expect(download.expires_at).to be_within(1.minute).of(30.days.from_now)
    download.update!(expires_at: 1.hour.ago)
    QuestionDownloadCleanupJob.perform_now
    expect(download.reload).to have_attributes(status: 'expired')
    expect(download.file).not_to be_attached
    get "/api/v1/question_downloads/#{download.id}/file", headers: auth_headers(admin)
    expect(response).to have_http_status(:not_found)
    perform_enqueued_jobs { post "/api/v1/question_downloads/#{download.id}/retry", headers: auth_headers(admin) }
    expect(download.reload.status).to eq('ready')
  end

  it 'is audited' do
    request_download
    expect(AuditLog.where(action: 'question.download_requested').count).to eq(1)
  end
end
# rubocop:enable RSpec/MultipleMemoizedHelpers, Layout/LineLength
