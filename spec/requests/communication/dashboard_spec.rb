require 'rails_helper'

# rubocop:disable Rails/SkipsModelValidations

RSpec.describe 'Dashboards', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:teacher_user) }
  let(:student) { create(:student_user) }

  describe 'GET /api/v1/dashboard/admin' do
    it 'returns zeros for an empty system', doc: 'dashboard_admin_empty' do
      get '/api/v1/dashboard/admin', headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to eq(
        students: { total: 0, active: 0 }, teachers: { total: 0, active: 0 }, locations: 0, classes: 0, batches: 0,
        questions_by_status: { draft: 0, ready: 0, needs_review: 0, archived: 0 },
        exams_by_phase: { draft: 0, upcoming: 0, open: 0, closed: 0, cancelled: 0 }, unread_notifications: 0
      )
    end

    it 'counts people, structure, questions, exams and unread notifications', doc: 'dashboard_admin' do
      create(:student_user)
      create(:student_user).update!(active: false)
      create(:teacher_user)
      create(:notification, user: admin)
      create(:notification, user: admin, read_at: Time.current)
      create(:location, active: false)
      create(:location)
      topic = create(:topic)
      section = topic.chapter.section
      base = { subject: section.subject, section: section, chapter: topic.chapter, topic: topic }
      ids = base.to_h { |k, v| ["#{k}_id", v.id] }
      %w[draft draft ready].each do |status|
        Question.insert_all([ids.merge('status' => status, 'code' => "Q#{SecureRandom.alphanumeric(5).upcase}")]) # rubocop:disable Rails/SkipsModelValidations
      end
      create_exam(status: 'draft')
      create_exam(status: 'published', window_start_at: 1.day.from_now, hard_login_at: 1.day.from_now + 10.minutes,
                  hard_end_at: 1.day.from_now + 3.hours)
      create_exam(status: 'published', window_start_at: 1.hour.ago, hard_login_at: 50.minutes.ago, hard_end_at: 2.hours.from_now)
      create_exam(status: 'cancelled')
      get '/api/v1/dashboard/admin', headers: auth_headers(admin)
      data = json[:data]
      expect(data[:students]).to include(total: 2, active: 1)
      expect(data[:teachers]).to eq(total: 1, active: 1)
      expect(data).to include(locations: 3, batches: 2, classes: 2)
      expect(data[:questions_by_status]).to eq(draft: 2, ready: 1, needs_review: 0, archived: 0)
      expect(data[:exams_by_phase]).to eq(draft: 1, upcoming: 1, open: 1, closed: 0, cancelled: 1)
      expect(data[:unread_notifications]).to eq(1)
    end

    it 'is admin only' do
      [teacher, student].each do |user|
        get '/api/v1/dashboard/admin', headers: auth_headers(user)
        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  describe 'GET /api/v1/dashboard/teacher' do
    it 'returns counts for the teachers own batches, subjects and exams', doc: 'dashboard_teacher' do
      batch = create(:batch)
      create(:student_user, batch: batch)
      create(:student_user)
      subject = create(:subject)
      assign_teacher(teacher, batch)
      teacher.teacher_subjects.create!(subject: subject)
      create_exam(status: 'draft', creator: teacher)
      create_exam(status: 'draft')
      create(:notification, user: teacher)
      get '/api/v1/dashboard/teacher', headers: auth_headers(teacher)
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(batches: 1, subjects: 2, unread_notifications: 1)
      expect(json[:data][:students]).to eq(total: 1, active: 1)
      expect(json[:data][:exams_by_phase]).to include(draft: 1)
      expect(json[:data][:questions_by_status]).to eq(draft: 0, ready: 0, needs_review: 0, archived: 0)
    end

    it 'is teacher only' do
      [admin, student].each do |user|
        get '/api/v1/dashboard/teacher', headers: auth_headers(user)
        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  def create_exam(attrs)
    creator = attrs.delete(:creator) || admin
    Exam.new({ title: 'Test', creator: creator, duration_minutes: 60 }.merge(attrs)).tap { |e| e.save!(validate: false) }
  end
end

# rubocop:enable Rails/SkipsModelValidations
