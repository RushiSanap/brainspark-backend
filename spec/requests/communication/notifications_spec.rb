require 'rails_helper'

RSpec.describe 'Notifications', type: :request do
  let(:student) { create(:student_user) }
  let(:other) { create(:student_user) }

  describe 'GET /api/v1/notifications' do
    it 'lists own notifications newest first with unread_count in meta', doc: 'notifications_index' do
      old = create(:notification, user: student, title: 'Old', created_at: 2.days.ago)
      fresh = create(:notification, user: student, title: 'Fresh')
      create(:notification, user: student, title: 'Read one', read_at: 1.hour.ago, created_at: 1.day.ago)
      create(:notification, user: other, title: 'Not mine')
      get '/api/v1/notifications', headers: auth_headers(student)
      expect(response).to have_http_status(:ok)
      expect(json[:data].pluck(:title)).to eq(['Fresh', 'Read one', 'Old'])
      expect(json[:meta]).to eq(page: 1, per_page: 20, total: 3, pages: 1, unread_count: 2)
      expect(json[:data].first).to include(id: fresh.id, kind: 'exam_scheduled', read: false, read_at: nil)
      expect(old.reload.read_at).to be_nil
    end

    it 'filters unread and paginates' do
      create_list(:notification, 3, user: student)
      create(:notification, user: student, read_at: Time.current)
      get '/api/v1/notifications', params: { unread: 'true', per_page: 2, page: 2 }, headers: auth_headers(student)
      expect(json[:data].size).to eq(1)
      expect(json[:meta]).to include(total: 3, pages: 2, page: 2, unread_count: 3)
    end

    it 'works for staff too and requires sign in' do
      admin = create(:user, :admin)
      create(:notification, user: admin)
      get '/api/v1/notifications', headers: auth_headers(admin)
      expect(json[:data].size).to eq(1)
      get '/api/v1/notifications'
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /api/v1/notifications/unread_count' do
    it 'counts only own unread notifications', doc: 'notifications_unread_count' do
      create_list(:notification, 2, user: student)
      create(:notification, user: student, read_at: Time.current)
      create(:notification, user: other)
      get '/api/v1/notifications/unread_count', headers: auth_headers(student)
      expect(json).to eq(data: { unread_count: 2 })
    end
  end

  describe 'POST /api/v1/notifications/:id/read' do
    it 'marks one notification read', doc: 'notifications_read' do
      n = create(:notification, user: student)
      post "/api/v1/notifications/#{n.id}/read", headers: auth_headers(student)
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(id: n.id, read: true)
      expect(n.reload.read_at).to be_present
    end

    it 'does not touch the read time again and hides other users notifications' do
      n = create(:notification, user: student, read_at: 1.day.ago)
      expect { post "/api/v1/notifications/#{n.id}/read", headers: auth_headers(student) }.not_to(change { n.reload.read_at })
      foreign = create(:notification, user: other)
      post "/api/v1/notifications/#{foreign.id}/read", headers: auth_headers(student)
      expect(response).to have_http_status(:not_found)
      expect(foreign.reload.read_at).to be_nil
    end
  end

  describe 'POST /api/v1/notifications/read_all' do
    it 'marks only own notifications read', doc: 'notifications_read_all' do
      create_list(:notification, 2, user: student)
      theirs = create(:notification, user: other)
      post '/api/v1/notifications/read_all', headers: auth_headers(student)
      expect(json[:data]).to eq(updated: 2, unread_count: 0)
      expect(student.notifications.unread).to be_empty
      expect(theirs.reload.read_at).to be_nil
    end
  end
end
