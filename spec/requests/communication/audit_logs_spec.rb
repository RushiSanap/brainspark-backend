require 'rails_helper'

# rubocop:disable RSpec/MultipleMemoizedHelpers

RSpec.describe 'Audit logs', type: :request do
  let(:admin) { create(:user, :admin, name: 'Asha Admin') }
  let(:teacher) { create(:teacher_user) }
  let(:student) { create(:student_user) }
  let!(:old_log) do
    create(:audit_log, actor: teacher, action: 'questions.update', auditable_type: 'Question', auditable_id: 7, created_at: 10.days.ago)
  end
  let!(:user_log) do
    create(:audit_log, actor: admin, action: 'users.create', auditable_type: 'User', auditable_id: student.id,
                       changeset: { 'name' => [nil, 'Zed'] }, metadata: { role: 'student' }, created_at: 1.hour.ago)
  end
  let!(:login_log) { create(:audit_log, actor: student, action: 'auth.login', created_at: 2.hours.ago) }

  describe 'GET /api/v1/audit_logs' do
    it 'lists newest first with the actor name', doc: 'audit_logs_index' do
      get '/api/v1/audit_logs', headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data].pluck(:id)).to eq([user_log.id, login_log.id, old_log.id])
      expect(json[:data].first).to include(action: 'users.create', actor_name: 'Asha Admin', auditable_type: 'User',
                                           changeset: { name: [nil, 'Zed'] })
      expect(json[:data].first[:actor]).to include(id: admin.id, role: 'admin')
      expect(json[:meta]).to include(page: 1, total: 3)
    end

    it 'filters by actor, action, record, date range and text' do
      {
        { actor_id: teacher.id } => [old_log], { action: 'users.' } => [user_log], { action: 'auth.login' } => [login_log],
        { auditable_type: 'Question', auditable_id: 7 } => [old_log], { from: 3.days.ago.to_date.iso8601 } => [user_log, login_log],
        { to: 5.days.ago.to_date.iso8601 } => [old_log], { from: 11.days.ago.to_date.iso8601, to: 9.days.ago.to_date.iso8601 } => [old_log],
        { q: 'asha' } => [user_log], { q: 'zed' } => [user_log], { q: 'auth' } => [login_log]
      }.each do |filter, expected|
        get '/api/v1/audit_logs', params: filter, headers: auth_headers(admin)
        expect(json[:data].pluck(:id)).to match_array(expected.map(&:id)), "filter #{filter}"
      end
    end

    it 'includes the date given as `to` for the whole day' do
      get '/api/v1/audit_logs', params: { to: Date.current.iso8601 }, headers: auth_headers(admin)
      expect(json[:data].size).to eq(3)
    end

    it 'rejects invalid dates' do
      get '/api/v1/audit_logs', params: { from: 'yesterday-ish' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'paginates' do
      get '/api/v1/audit_logs', params: { per_page: 2, page: 2 }, headers: auth_headers(admin)
      expect(json[:data].size).to eq(1)
      expect(json[:meta]).to include(total: 3, pages: 2)
    end

    it 'is admin only' do
      [teacher, student].each do |user|
        get '/api/v1/audit_logs', headers: auth_headers(user)
        expect(response).to have_http_status(:forbidden)
      end
      get '/api/v1/audit_logs'
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /api/v1/audit_logs/export' do
    it 'downloads the filtered rows as xlsx and logs the export' do
      get '/api/v1/audit_logs/export', params: { action: 'users.' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
      expect(response.headers['Content-Disposition']).to include('attachment', 'audit-log-')
      Tempfile.create(['audit', '.xlsx'], binmode: true) do |f|
        f.write(response.body)
        f.flush
        rows = Roo::Excelx.new(f.path).sheet(0).to_a
        expect(rows.first).to include('Time', 'Actor', 'Action')
        expect(rows.size).to eq(2)
        expect(rows.last).to include('Asha Admin', 'users.create', 'User')
      end
      expect(AuditLog.where(action: 'audit_logs.export', actor: admin)).to exist
    end

    it 'is admin only' do
      get '/api/v1/audit_logs/export', headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end
  end
end

# rubocop:enable RSpec/MultipleMemoizedHelpers
