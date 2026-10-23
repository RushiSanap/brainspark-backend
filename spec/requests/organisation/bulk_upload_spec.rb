require 'rails_helper'

# rubocop:disable RSpec/MessageSpies, RSpec/MultipleMemoizedHelpers

RSpec.describe 'Bulk upload and credential sheets', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:teacher_user) }
  let(:grade) { create(:grade, level: 11) }
  let(:course) { create(:course, location: create(:location, name: 'Pune'), grade: grade) }
  let!(:batch) { create(:batch, course: course, name: 'Batch A', batch_type: 'regular') }
  let(:header) { Users::BulkUploadTemplate::HEADERS.join(',') }

  def upload(*lines, name: 'students.csv')
    Rack::Test::UploadedFile.new(StringIO.new(([header] + lines).join("\n")), 'text/csv', original_filename: name)
  end

  describe 'GET /api/v1/users/bulk_upload_template' do
    it 'downloads a CSV with a header and one sample row' do
      get '/api/v1/users/bulk_upload_template', headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/csv')
      expect(response.headers['Content-Disposition']).to include('attachment', '.csv')
      rows = CSV.parse(response.body)
      expect(rows.size).to eq(2)
      expect(rows.first).to eq(%w[name username password roll_number location class batch_type batch parent_name parent_mobile parent_email
                                  email mobile extra_time_percent])
    end

    it 'is admin only' do
      get '/api/v1/users/bulk_upload_template', headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST /api/v1/users/bulk_upload' do
    it 'accepts the downloaded template as-is when the sample names exist' do
      create(:batch, course: course, name: 'PCM', batch_type: 'regular')
      get '/api/v1/users/bulk_upload_template', headers: auth_headers(admin)
      file = Rack::Test::UploadedFile.new(StringIO.new(response.body), 'text/csv', original_filename: 't.csv')
      post '/api/v1/users/bulk_upload', params: { file: file }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data][:users].first).to include(name: 'Aarav Sharma', username: 'aarav12')
    end

    it 'creates students and returns their credentials once', doc: 'users_bulk_upload' do
      expect(Exams::SyncRoster).to receive(:call).twice
      post '/api/v1/users/bulk_upload', headers: auth_headers(admin), params: {
        file: upload('Aarav Sharma,,,12,Pune,Class 11,Regular,Batch A,Rakesh,9876543210,rakesh@example.com,,,0',
                     'Diya Patel,diya,Welcome9,13,Pune,11,Regular,Batch A,,,,,,')
      }
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(dry_run: false, total_rows: 2, created_count: 2)
      expect(json[:data][:users].first).to include(row: 2, name: 'Aarav Sharma', username: 'aarav12', batch: batch.display_name)
      expect(json[:data][:users].first[:password]).to be_present
      expect(json[:data][:users].last).to include(username: 'diya', password: 'Welcome9')
      expect(User.where(role: 'student').count).to eq(2)
      log = AuditLog.find_by!(action: 'users.bulk_upload')
      expect(log.metadata).to include('count' => 2, 'filename' => 'students.csv')
      expect(log.to_json).not_to include('Welcome9')
    end

    it 'supports dry_run', doc: 'users_bulk_upload_dry_run' do
      post '/api/v1/users/bulk_upload', headers: auth_headers(admin),
                                        params: { dry_run: 'true', file: upload('Aarav Sharma,,,12,Pune,11,Regular,Batch A,,,,,,') }
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(dry_run: true, valid_count: 1, created_count: 0)
      expect(json[:data][:users].first).not_to have_key(:password)
      expect(User.where(role: 'student')).to be_empty
      expect(AuditLog.where(action: 'users.bulk_upload')).to be_empty
    end

    it 'returns every row error and saves nothing', doc: 'users_bulk_upload_errors' do
      post '/api/v1/users/bulk_upload', headers: auth_headers(admin), params: {
        file: upload('Good,,,1,Pune,11,Regular,Batch A,,,,,,', ',,,2,Pune,11,Regular,Batch A,,,,,,',
                     'Lost,,,3,Atlantis,11,Regular,Batch A,,,,,,')
      }
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('2 of 3 rows have errors', 'Nothing was saved')
      expect(json[:row_errors]).to eq([
                                        { row: 3, name: nil, messages: ['Name is required.'] },
                                        { row: 4, name: 'Lost', messages: ["Location 'Atlantis' was not found."] }
                                      ])
      expect(User.where(role: 'student')).to be_empty
    end

    it 'validates the upload itself' do
      post '/api/v1/users/bulk_upload', headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors]).to eq(['Choose a CSV or XLSX file to upload.'])
    end

    it 'is admin only' do
      post '/api/v1/users/bulk_upload', headers: auth_headers(teacher),
                                        params: { file: upload('A,,,1,Pune,11,Regular,Batch A,,,,,,') }
      expect(response).to have_http_status(:forbidden)
      expect(User.where(role: 'student')).to be_empty
    end
  end

  describe 'POST /api/v1/users/credential_sheet' do
    let(:entries) do
      [{ name: 'Aarav Sharma', username: 'aarav12', password: 'Welcome9', batch: 'Pune - JEE - A' },
       { name: 'Diya', username: 'diya', password: 'Xyz12345', batch: '' }]
    end

    it 'builds an xlsx from the supplied entries only', doc: nil do
      post '/api/v1/users/credential_sheet', params: { format: 'xlsx', entries: entries }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
      expect(response.headers['Content-Disposition']).to include('attachment', 'credentials-', '.xlsx')
      Tempfile.create(['out', '.xlsx'], binmode: true) do |f|
        f.write(response.body)
        f.flush
        rows = Roo::Excelx.new(f.path).sheet(0).to_a
        expect(rows.first).to eq(['#', 'Name', 'Username', 'Password', 'Batch'])
        expect(rows[1]).to eq([1, 'Aarav Sharma', 'aarav12', 'Welcome9', 'Pune - JEE - A'])
        expect(rows.size).to eq(3)
      end
      log = AuditLog.find_by!(action: 'users.credential_sheet')
      expect(log.metadata).to include('count' => 2)
      expect(log.to_json).not_to include('Welcome9')
      expect(User.where(username: 'aarav12')).to be_empty
    end

    it 'builds a pdf' do
      post '/api/v1/users/credential_sheet', params: { format: 'pdf', entries: entries }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('application/pdf')
      expect(response.body[0, 4]).to eq('%PDF')
    end

    it 'validates format and entries' do
      post '/api/v1/users/credential_sheet', params: { format: 'doc', entries: entries }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('Format must be')
      post '/api/v1/users/credential_sheet', params: { format: 'xlsx', entries: [] }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors]).to eq(['Provide at least one entry.'])
    end

    it 'is admin only' do
      post '/api/v1/users/credential_sheet', params: { format: 'xlsx', entries: entries }, headers: auth_headers(teacher), as: :json
      expect(response).to have_http_status(:forbidden)
    end
  end
end

# rubocop:enable RSpec/MessageSpies, RSpec/MultipleMemoizedHelpers
