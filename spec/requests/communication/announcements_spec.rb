require 'rails_helper'

# rubocop:disable RSpec/IndexedLet, RSpec/LetSetup, RSpec/MultipleMemoizedHelpers

RSpec.describe 'Announcements', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:teacher_user) }
  let(:grade11) { create(:grade, level: 11) }
  let(:grade9) { create(:grade, level: 9) }
  let(:pune) { create(:location, name: 'Pune') }
  let(:mumbai) { create(:location, name: 'Mumbai') }
  let(:course_pune) { create(:course, location: pune, grade: grade11) }
  let(:course_mumbai) { create(:course, location: mumbai, grade: grade9) }
  let(:batch_pune) { create(:batch, course: course_pune, name: 'P1', batch_type: 'regular') }
  let(:batch_mumbai) { create(:batch, course: course_mumbai, name: 'M1') }
  let!(:pune_student) { create(:student_user, batch: batch_pune) }
  let!(:mumbai_student) { create(:student_user, batch: batch_mumbai) }

  describe 'POST /api/v1/announcements' do
    it 'publishes to everyone and notifies every active student (no email)', doc: 'announcements_create' do
      create(:student_user, batch: batch_pune).update!(active: false)
      post '/api/v1/announcements', params: { title: 'Holiday', body: 'Closed on Friday', audience: { all: true } },
                                    headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(title: 'Holiday', audience: { all: true }, status: 'current')
      expect(json[:data][:author]).to eq(id: admin.id, name: admin.name)
      expect(json[:meta]).to eq(notified: 2)
      notes = Notification.where(kind: 'announcement')
      expect(notes.pluck(:user_id)).to contain_exactly(pune_student.id, mumbai_student.id)
      expect(notes.first.data).to eq('announcement_id' => json[:data][:id])
      expect(enqueued_jobs.pluck('job_class')).not_to include('NotificationEmailJob')
      expect(AuditLog.where(action: 'announcements.create', actor: admin)).to exist
    end

    it 'targets locations, classes and batches (admin)' do
      post '/api/v1/announcements', params: { title: 'Pune only', body: 'x', audience: { location_ids: [pune.id] } },
                                    headers: auth_headers(admin), as: :json
      expect(Notification.where(kind: 'announcement').pluck(:user_id)).to eq([pune_student.id])
      post '/api/v1/announcements', params: { title: 'Class 9', body: 'x', audience: { grade_ids: [grade9.id] } },
                                    headers: auth_headers(admin), as: :json
      expect(Notification.where(title: 'Class 9').pluck(:user_id)).to eq([mumbai_student.id])
      post '/api/v1/announcements', params: { title: 'Batches', body: 'x', audience: { batch_ids: [batch_pune.id, batch_mumbai.id] } },
                                    headers: auth_headers(admin), as: :json
      expect(Notification.where(title: 'Batches').count).to eq(2)
    end

    context 'when a teacher announces' do
      before { assign_teacher(teacher, batch_pune) }

      it 'lets a teacher announce to a batch they teach, and denies students' do
        post '/api/v1/announcements', params: { title: 'T', body: 'x', audience: { batch_ids: [batch_pune.id] } },
                                      headers: auth_headers(teacher), as: :json
        expect(response).to have_http_status(:created)
        expect(Notification.where(title: 'T').pluck(:user_id)).to eq([pune_student.id])
        post '/api/v1/announcements', params: { title: 'S', body: 'x', audience: { batch_ids: [batch_pune.id] } },
                                      headers: auth_headers(pune_student), as: :json
        expect(response).to have_http_status(:forbidden)
      end

      it 'refuses a batch they do not teach (403) and sends nothing' do
        post '/api/v1/announcements', params: { title: 'Mumbai', body: 'x', audience: { batch_ids: [batch_mumbai.id] } },
                                      headers: auth_headers(teacher), as: :json
        expect(response).to have_http_status(:forbidden)
        post '/api/v1/announcements', params: { title: 'Mixed', body: 'x', audience: { batch_ids: [batch_pune.id, batch_mumbai.id] } },
                                      headers: auth_headers(teacher), as: :json
        expect(response).to have_http_status(:forbidden)
        expect(Announcement.where(title: %w[Mumbai Mixed])).to be_empty
        expect(Notification.where(kind: 'announcement')).to be_empty
      end

      it 'refuses all, location and grade audiences (403)' do
        [{ all: true }, { location_ids: [pune.id] }, { grade_ids: [grade11.id] },
         { batch_ids: [batch_pune.id], location_ids: [pune.id] }].each do |audience|
          post '/api/v1/announcements', params: { title: 'Wide', body: 'x', audience: audience }, headers: auth_headers(teacher), as: :json
          expect(response).to have_http_status(:forbidden), "audience #{audience}"
        end
        expect(Announcement.where(title: 'Wide')).to be_empty
      end

      it 'refuses an update of their announcement to an untaught audience (403) and keeps the old one' do
        mine = create(:announcement, author: teacher, title: 'Mine', audience: { 'batch_ids' => [batch_pune.id] })
        patch "/api/v1/announcements/#{mine.id}", params: { audience: { batch_ids: [batch_mumbai.id] } }, headers: auth_headers(teacher),
                                                  as: :json
        expect(response).to have_http_status(:forbidden)
        patch "/api/v1/announcements/#{mine.id}", params: { audience: { all: true } }, headers: auth_headers(teacher), as: :json
        expect(response).to have_http_status(:forbidden)
        expect(mine.reload.audience).to eq('batch_ids' => [batch_pune.id])
      end

      it 'lets a teacher update the title of their own announcement without touching the audience' do
        mine = create(:announcement, author: teacher, title: 'Mine', audience: { 'batch_ids' => [batch_pune.id] })
        patch "/api/v1/announcements/#{mine.id}", params: { title: 'Renamed' }, headers: auth_headers(teacher), as: :json
        expect(response).to have_http_status(:ok)
        expect(json[:data]).to include(title: 'Renamed')
      end
    end

    it 'lets admins announce to everything, locations, grades and batches' do
      post '/api/v1/announcements', params: { title: 'Everyone', body: 'x', audience: { all: true } }, headers: auth_headers(admin),
                                    as: :json
      expect(response).to have_http_status(:created)
      post '/api/v1/announcements', params: { title: 'Grade', body: 'x', audience: { grade_ids: [grade9.id] } },
                                    headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:created)
    end

    it 'denies students' do
      post '/api/v1/announcements', params: { title: 'S', body: 'x', audience: { all: true } }, headers: auth_headers(pune_student),
                                    as: :json
      expect(response).to have_http_status(:forbidden)
    end

    it 'validates title, body and audience', doc: 'announcements_create_invalid' do
      post '/api/v1/announcements', params: { title: '', body: '', audience: { all: true } }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors]).to include("Title can't be blank", "Body can't be blank")
      post '/api/v1/announcements', params: { title: 'T', body: 'b', audience: {} }, headers: auth_headers(admin), as: :json
      expect(json[:errors].first).to include('Choose who')
      post '/api/v1/announcements', params: { title: 'T', body: 'b', audience: { batch_ids: [0] } }, headers: auth_headers(admin), as: :json
      expect(json[:errors].first).to include('Unknown batch ids')
      post '/api/v1/announcements', params: { title: 'T', body: 'b', audience: { all: true }, published_at: 'soon' },
                                    headers: auth_headers(admin), as: :json
      expect(json[:errors].first).to include('valid date')
      post '/api/v1/announcements', params: { title: 'T', body: 'b', audience: { all: true }, expires_at: 2.days.ago.iso8601 },
                                    headers: auth_headers(admin), as: :json
      expect(json[:errors].first).to include('expiry')
      expect(Announcement.count).to eq(0)
    end

    it 'schedules notifications for a future publish time' do
      at = 2.days.from_now.iso8601
      post '/api/v1/announcements', params: { title: 'Later', body: 'x', audience: { all: true }, published_at: at },
                                    headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:created)
      expect(json[:data][:status]).to eq('scheduled')
      expect(json[:meta][:notified]).to eq(0)
      expect(Notification.count).to eq(0)
      expect(AnnouncementPublishJob).to have_been_enqueued.with(json[:data][:id])
    end
  end

  describe 'GET /api/v1/announcements' do
    let!(:everyone) { create(:announcement, title: 'Everyone', audience: { 'all' => true }, author: admin) }
    let!(:pune_only) { create(:announcement, title: 'Pune', audience: { 'location_ids' => [pune.id] }, author: admin) }
    let!(:batch_only) { create(:announcement, title: 'M1 batch', audience: { 'batch_ids' => [batch_mumbai.id] }, author: admin) }
    let!(:grade_only) { create(:announcement, title: 'Class 11', audience: { 'grade_ids' => [grade11.id] }, author: admin) }
    let!(:expired) { create(:announcement, title: 'Expired', published_at: 3.days.ago, expires_at: 1.day.ago, author: admin) }
    let!(:scheduled) { create(:announcement, title: 'Scheduled', published_at: 1.day.from_now, author: admin) }

    it 'shows students only current announcements for their audience', doc: 'announcements_index' do
      get '/api/v1/announcements', headers: auth_headers(pune_student)
      expect(response).to have_http_status(:ok)
      expect(json[:data].pluck(:title)).to contain_exactly('Everyone', 'Pune', 'Class 11')
      expect(json[:meta]).to include(total: 3)
      get '/api/v1/announcements', headers: auth_headers(mumbai_student)
      expect(json[:data].pluck(:title)).to contain_exactly('Everyone', 'M1 batch')
    end

    it 'ignores scope=all for students' do
      get '/api/v1/announcements', params: { scope: 'all' }, headers: auth_headers(pune_student)
      expect(json[:data].pluck(:title)).not_to include('Expired', 'Scheduled')
    end

    it 'shows admins current announcements, or everything with scope=all' do
      get '/api/v1/announcements', headers: auth_headers(admin)
      expect(json[:data].pluck(:title)).to contain_exactly('Everyone', 'Pune', 'M1 batch', 'Class 11')
      get '/api/v1/announcements', params: { scope: 'all' }, headers: auth_headers(admin)
      expect(json[:data].pluck(:title)).to include('Expired', 'Scheduled')
      expect(json[:data].pluck(:status)).to include('expired', 'scheduled', 'current')
    end

    it 'shows teachers announcements for their batches, plus their own with scope=all' do
      assign_teacher(teacher, batch_pune)
      mine = create(:announcement, title: 'Mine', author: teacher, audience: { 'location_ids' => [mumbai.id] }, expires_at: 1.hour.ago)
      get '/api/v1/announcements', headers: auth_headers(teacher)
      expect(json[:data].pluck(:title)).to contain_exactly('Everyone', 'Pune', 'Class 11')
      get '/api/v1/announcements', params: { scope: 'all' }, headers: auth_headers(teacher)
      expect(json[:data].pluck(:title)).to contain_exactly('Everyone', 'Pune', 'Class 11', 'Mine')
      expect(json[:data].pluck(:id)).to include(mine.id)
    end

    it 'shows a single visible announcement and hides the rest' do
      get "/api/v1/announcements/#{pune_only.id}", headers: auth_headers(pune_student)
      expect(response).to have_http_status(:ok)
      get "/api/v1/announcements/#{pune_only.id}", headers: auth_headers(mumbai_student)
      expect(response).to have_http_status(:not_found)
      get "/api/v1/announcements/#{expired.id}", headers: auth_headers(pune_student)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'PATCH and DELETE /api/v1/announcements/:id' do
    let!(:mine) { create(:announcement, author: teacher, title: 'Mine') }
    let!(:admins) { create(:announcement, author: admin, title: 'Admins') }

    it 'lets teachers change their own announcement only', doc: 'announcements_update' do
      assign_teacher(teacher, batch_pune)
      patch "/api/v1/announcements/#{mine.id}", params: { title: 'Renamed', audience: { batch_ids: [batch_pune.id] } },
                                                headers: auth_headers(teacher), as: :json
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(title: 'Renamed', audience: { batch_ids: [batch_pune.id] })
      expect(AuditLog.find_by(action: 'announcements.update').changeset).to include('title' => %w[Mine Renamed])
    end

    it 'stops teachers changing or deleting other peoples announcements' do
      patch "/api/v1/announcements/#{admins.id}", params: { title: 'Hacked' }, headers: auth_headers(teacher), as: :json
      expect(response).to have_http_status(:forbidden)
      expect(admins.reload.title).to eq('Admins')
      delete "/api/v1/announcements/#{admins.id}", headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      expect(Announcement.exists?(admins.id)).to be(true)
    end

    it 'lets admins change and delete anything' do
      patch "/api/v1/announcements/#{mine.id}", params: { body: 'Edited' }, headers: auth_headers(admin), as: :json
      expect(json[:data][:body]).to eq('Edited')
      delete "/api/v1/announcements/#{mine.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:no_content)
      expect(Announcement.exists?(mine.id)).to be(false)
      expect(AuditLog.where(action: 'announcements.delete')).to exist
    end

    it 'does not re-notify on update and validates' do
      patch "/api/v1/announcements/#{mine.id}", params: { title: '' }, headers: auth_headers(teacher), as: :json
      expect(response).to have_http_status(:unprocessable_content)
      patch "/api/v1/announcements/#{mine.id}", params: { title: 'Ok' }, headers: auth_headers(teacher), as: :json
      expect(Notification.count).to eq(0)
    end

    it 'denies students' do
      patch "/api/v1/announcements/#{mine.id}", params: { title: 'x' }, headers: auth_headers(pune_student), as: :json
      expect(response).to have_http_status(:forbidden)
    end
  end
end

# rubocop:enable RSpec/IndexedLet, RSpec/LetSetup, RSpec/MultipleMemoizedHelpers
