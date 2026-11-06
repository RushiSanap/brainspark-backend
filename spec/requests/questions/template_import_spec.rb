# rubocop:disable RSpec/MultipleMemoizedHelpers, Layout/LineLength
require 'rails_helper'
require 'zip'

RSpec.describe 'Question bulk import by template', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:headers) { auth_headers(admin) }
  let(:subject_record) { create(:subject, name: 'Biology') }
  let(:grade) { Grade.find_by(level: 11) || create(:grade, level: 11, name: 'Class 11') }
  let(:section) { create(:section, name: 'Botany', subject: subject_record, grade: grade) }
  let(:chapter) { create(:chapter, name: 'Plant kingdom', section: section) }
  let!(:topic) { create(:topic, name: 'Algae', chapter: chapter) }
  let!(:neet) { create(:target_exam, name: 'NEET') }
  let(:head) { Questions::BulkTemplate::HEADERS.join(',') }

  def row(**values)
    base = { subject: 'Biology', class: 'Class 11', section: 'Botany', chapter: 'Plant kingdom', topic: 'Algae', question_text: 'Which is an alga?',
             image_file: '', answer_type: 'single', option_a: 'Agaricus', option_b: 'Gelidium', option_c: 'Funaria', option_d: 'Pinus', option_e: '',
             option_f: '', correct_answer: 'B', difficulty: 'medium', target_exams: 'NEET', source: '', year: '', tags: 'pyq', solution_text: '' }.merge(values)
    Questions::BulkTemplate::HEADERS.map { |h| base[h.to_sym].to_s.include?(',') ? "\"#{base[h.to_sym]}\"" : base[h.to_sym].to_s }.join(',')
  end

  def sheet(*rows, name: 'questions.csv')
    text_upload("#{[head, *rows].join("\n")}\n", name: name, type: 'text/csv')
  end

  def zip(*names)
    file = Tempfile.new(['images', '.zip'], binmode: true)
    Zip::OutputStream.open(file.path) do |out|
      names.each do |name|
        out.put_next_entry(name)
        out.write(QuestionHelpers::ONE_PIXEL_PNG)
      end
      out.put_next_entry('notes.txt') if names.empty?
    end
    (@__uploads ||= []) << file
    Rack::Test::UploadedFile.new(file.path, 'application/zip', true, original_filename: 'images.zip')
  end

  def import(file, images = zip, dry_run: false, as: headers)
    post '/api/v1/questions/bulk_import', params: { file: file, images_zip: images, dry_run: dry_run }, headers: as
  end

  it 'serves the template with every column and sample rows' do
    get '/api/v1/questions/bulk_template', headers: headers
    expect(response).to have_http_status(:ok)
    expect(response.headers['Content-Disposition']).to include('brainspark-question-upload-template.csv')
    expect(response.body.lines.first.strip).to eq(head)
  end

  it 'checks a valid sheet without saving anything' do
    expect { import(sheet(row, row(question_text: 'Second', image_file: 'Q1.PNG')), zip('folder/q1.png', 'unused.png'), dry_run: true) }
      .not_to change(Question, :count)
    expect(response).to have_http_status(:ok)
    expect(json[:data]).to include(dry_run: true, total_rows: 2, valid_count: 2, created_count: 0)
    expect(json[:data][:questions].first).to include(row: 2, topic_path: 'Biology › Class 11 › Botany › Plant kingdom › Algae', answer_type: 'single')
    expect(json[:data][:questions].first).not_to have_key(:code)
    expect(json[:data][:warnings].first).to include('unused.png')
    expect(QuestionUpload.count).to eq(0)
  end

  it 'imports every row held back, keeps the sheet and ZIP, and shows nothing in the question bank' do
    expect { import(sheet(row, row(question_text: 'With image', image_file: 'q1.png', answer_type: 'multiple', correct_answer: 'A,C')), zip('q1.png')) }
      .to change(Question, :count).by(2)
    expect(response).to have_http_status(:created)
    upload = QuestionUpload.find(json[:data][:upload_id])
    expect(upload).to have_attributes(kind: 'template', total_rows: 2, created_count: 2, user_id: admin.id)
    expect(upload.sheet).to be_attached
    expect(upload.images_zip).to be_attached
    questions = upload.questions.order(:id)
    expect(questions.pluck(:status)).to all(eq('imported'))
    expect(questions.first.code).to match(/\AQ[A-Z0-9]{5}\z/)
    expect(questions.first.current_version.options.pluck(:label, :body_text)).to eq([%w[A Agaricus], %w[B Gelidium], %w[C Funaria], %w[D Pinus]])
    expect(questions.first.current_version.correct_options).to eq(['B'])
    expect(questions.first.target_exams).to eq([neet])
    expect(questions.first.tags).to include('pyq')
    expect(questions.last.current_version.question_image).to be_attached
    expect(questions.last.current_version.correct_options).to eq(%w[A C])

    get '/api/v1/questions', headers: headers
    expect(json[:data]).to be_empty
    get '/api/v1/questions/facets', headers: headers
    expect(json[:data][:total]).to eq(0)
    get '/api/v1/questions', params: { status: ['imported'], q: questions.first.code }, headers: headers
    expect(json[:data]).to be_empty
    expect(Taxonomy::Counts.for(:topic)[topic.id][:total]).to eq(0)
  end

  it 'takes numerical and subjective rows, and options inside an image' do
    import(sheet(row(answer_type: 'numerical', correct_answer: '5', option_a: '', option_b: '', option_c: '', option_d: ''),
                 row(answer_type: 'subjective', correct_answer: '', option_a: '', option_b: '', option_c: '', option_d: ''),
                 row(image_file: 'q1.png', question_text: '', option_a: '', option_b: '', option_c: '', option_d: '')), zip('q1.png'))
    expect(response).to have_http_status(:created)
    numerical, subjective, in_image = QuestionUpload.last.questions.order(:id).to_a
    expect(numerical.current_version.numeric_answer).to eq(5)
    expect(subjective.nature).to eq('subjective')
    expect(in_image.current_version).to have_attributes(option_mode: 'in_image', option_count: 4, display_mode: 'image')
  end

  it 'imports nothing and lists every problem when any row is wrong' do
    bad = [row(topic: 'Algea'), row(image_file: 'missing.png'), row(correct_answer: 'E'), row(question_text: ''), row(answer_type: 'mcq'), row(target_exams: 'Nope'),
           row(option_b: '')]
    expect { import(sheet(row, *bad), zip) }.not_to change(Question, :count)
    expect(response).to have_http_status(:unprocessable_content)
    expect(json[:row_errors].pluck(:row)).to eq([3, 4, 5, 6, 7, 8, 9])
    messages = json[:row_errors].to_h { |e| [e[:row], e[:messages].join(' ')] }
    expect(messages[3]).to include("Topic 'Algea' was not found in Biology › Class 11 › Botany › Plant kingdom")
    expect(messages[4]).to include("image_file 'missing.png' is not in the ZIP")
    expect(messages[5]).to include('E is not one of the options')
    expect(messages[6]).to include('Give the question text or an image_file')
    expect(messages[7]).to include('answer_type must be')
    expect(messages[8]).to include("Target exam 'Nope' was not found")
    expect(messages[9]).to include('no gaps')
    expect(QuestionUpload.count).to eq(0)
  end

  it 'allows at most 100 questions and needs a readable ZIP' do
    import(sheet(*Array.new(101) { row }), zip)
    expect(response).to have_http_status(:unprocessable_content)
    expect(json[:errors].first).to include('at most 100 questions')

    post '/api/v1/questions/bulk_import', params: { file: sheet(row) }, headers: headers
    expect(json[:errors].first).to include('Upload the ZIP')

    bad = Rack::Test::UploadedFile.new(sheet(row).path, 'application/zip', true, original_filename: 'images.zip')
    import(sheet(row), bad)
    expect(json[:errors].first).to include('could not be read')
  end

  it 'refuses a name that appears twice in the ZIP and files that are not images' do
    import(sheet(row(image_file: 'q1.png')), zip('a/q1.png', 'b/q1.png'))
    expect(json[:row_errors].first[:messages].join).to include('appears 2 times')

    file = Tempfile.new(['x', '.zip'], binmode: true)
    Zip::OutputStream.open(file.path) { |out| out.put_next_entry('q1.png') && out.write('not an image') }
    (@__uploads ||= []) << file
    import(sheet(row(image_file: 'q1.png')), Rack::Test::UploadedFile.new(file.path, 'application/zip', true, original_filename: 'images.zip'))
    expect(response).to have_http_status(:unprocessable_content)
  end

  it 'lets a teacher import only into their own subjects' do
    teacher = create(:user, :teacher)
    import(sheet(row), zip, as: auth_headers(teacher))
    expect(json[:row_errors].first[:messages].join).to include("not assigned to the subject 'Biology'")

    teacher.teacher_subjects.create!(subject: subject_record)
    import(sheet(row), zip, as: auth_headers(teacher))
    expect(response).to have_http_status(:created)
    expect(QuestionUpload.last.user_id).to eq(teacher.id)
  end

  it 'is closed to students' do
    import(sheet(row), zip, as: auth_headers(create(:user, :student)))
    expect(response).to have_http_status(:forbidden)
  end

  it 'lets the owner decide Draft or Ready, one question at a time' do
    import(sheet(row, row(question_text: 'Second')), zip)
    first, second = QuestionUpload.last.questions.order(:id).to_a
    patch "/api/v1/questions/#{first.id}", params: { status: 'draft' }, headers: headers
    expect(response).to have_http_status(:ok)
    patch "/api/v1/questions/#{second.id}", params: { status: 'ready' }, headers: headers
    expect(response).to have_http_status(:ok)
    expect([first, second].map { |q| q.reload.status }).to eq(%w[draft ready])
    get '/api/v1/questions', headers: headers
    expect(json[:data].pluck(:id)).to contain_exactly(first.id, second.id)
  end

  it 'keeps a held-back question away from everybody but its owner and admins' do
    teacher = create(:user, :teacher)
    teacher.teacher_subjects.create!(subject: subject_record)
    import(sheet(row), zip, as: auth_headers(teacher))
    held = QuestionUpload.last.questions.first
    other = create(:user, :teacher)
    other.teacher_subjects.create!(subject: subject_record)
    get "/api/v1/questions/#{held.id}", headers: auth_headers(other)
    expect(response).to have_http_status(:not_found)
    get "/api/v1/questions/#{held.id}", headers: auth_headers(teacher)
    expect(response).to have_http_status(:ok)
    get "/api/v1/questions/#{held.id}", headers: headers
    expect(response).to have_http_status(:ok)
  end
end
# rubocop:enable RSpec/MultipleMemoizedHelpers, Layout/LineLength
