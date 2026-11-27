# rubocop:disable Layout/LineLength, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Exam assignments and roster API', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:exam) { create(:xb_exam, :scheduled, creator: admin) }
  let(:loc_a) { create(:location, name: 'Pune') }
  let(:loc_b) { create(:location, name: 'Mumbai') }
  let(:grade11) { create(:grade, level: 11) }
  let(:course_a) { create(:course, location: loc_a, grade: grade11) }
  let(:course_b) { create(:course, location: loc_b, grade: grade11) }
  let(:batch_a) { create(:batch, course: course_a, name: 'A1') }
  let(:batch_b) { create(:batch, course: course_b, name: 'B1') }
  let!(:in_a) { create_list(:student_user, 2, batch: batch_a) }
  let!(:in_b) { create(:student_user, batch: batch_b) }

  describe 'POST /exams/:id/roster_preview' do
    it 'resolves the draft without saving it' do
      post "/api/v1/exams/#{exam.id}/roster_preview", params: { grade_ids: [grade11.id], location_ids: [loc_a.id] }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:ok)
      expect(json[:data].pluck(:student_id)).to match_array(in_a.map(&:id))
      expect(exam.assignments.count).to eq(0)
    end

    it 'follows the draft as it changes, without a saved roster' do
      post "/api/v1/exams/#{exam.id}/roster_preview", params: { batch_ids: [batch_b.id] }, headers: auth_headers(admin), as: :json
      expect(json[:data].pluck(:student_id)).to eq([in_b.id])
      expect(json[:data].first[:via]).to eq(['batch'])
      expect(json[:data].first[:on_roster]).to be(false)
    end
  end

  describe 'PUT /exams/:id/assignments' do
    it 'stores class, batch and individual rows', doc: 'exams_assignments_update' do
      extra = create(:student_user)
      put "/api/v1/exams/#{exam.id}/assignments", params: { grade_ids: [grade11.id], batch_ids: [batch_a.id], student_ids: [extra.id] }.to_json,
                                                  headers: auth_headers(admin).merge('CONTENT_TYPE' => 'application/json')
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data).to include(grade_ids: [grade11.id], batch_ids: [batch_a.id], student_ids: [extra.id], location_ids: [], roster_size: 4)
      expect(data[:rows].map do |r|
        [r[:type], r[:label]]
      end).to include(['Grade', grade11.name], ['Batch', batch_a.display_name], ['User', extra.name])
      expect(exam.assignments.count).to eq(3)
      expect(AuditLog.where(action: 'exam.assignments_changed').count).to eq(1)
    end

    it 'limits class rows by location (one row per class and location)' do
      put "/api/v1/exams/#{exam.id}/assignments", params: { grade_ids: [grade11.id], location_ids: [loc_a.id] },
                                                  headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(location_ids: [loc_a.id], roster_size: 2)
      get "/api/v1/exams/#{exam.id}/roster", headers: auth_headers(admin)
      expect(json[:data].pluck(:student_id)).to match_array(in_a.map(&:id))

      put "/api/v1/exams/#{exam.id}/assignments", params: { grade_ids: [grade11.id], location_ids: [loc_a.id, loc_b.id] },
                                                  headers: auth_headers(admin), as: :json
      expect(exam.assignments.count).to eq(2)
      expect(json[:data][:roster_size]).to eq(3)
    end

    it 'replaces only the kinds that are sent and clears with []' do
      exam.assignments.create!(assignable_type: 'Batch', assignable_id: batch_b.id)
      put "/api/v1/exams/#{exam.id}/assignments", params: { grade_ids: [grade11.id] }, headers: auth_headers(admin), as: :json
      expect(exam.assignments.pluck(:assignable_type)).to match_array(%w[Grade Batch])
      put "/api/v1/exams/#{exam.id}/assignments", params: { batch_ids: [] }, headers: auth_headers(admin), as: :json
      expect(exam.assignments.pluck(:assignable_type)).to eq(['Grade'])
    end

    it 'validates ids and inactive students' do
      put "/api/v1/exams/#{exam.id}/assignments", params: { batch_ids: [0] }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(422)
      put "/api/v1/exams/#{exam.id}/assignments", params: { grade_ids: [0] }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(422)
      in_a.first.update!(active: false)
      put "/api/v1/exams/#{exam.id}/assignments", params: { student_ids: [in_a.first.id] }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(422)
      put "/api/v1/exams/#{exam.id}/assignments", params: { location_ids: [loc_a.id] }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(422)
      put "/api/v1/exams/#{exam.id}/assignments", params: { batch_ids: ['x'] }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(422)
    end

    it 'lets teachers assign only their batches and students in them (never whole classes)' do
      own = create(:xb_exam, :scheduled, creator: teacher)
      assign_teacher(teacher, batch_a)
      h = auth_headers(teacher)
      put "/api/v1/exams/#{own.id}/assignments", params: { batch_ids: [batch_a.id], student_ids: [in_a.first.id] }, headers: h, as: :json
      expect(response).to have_http_status(:ok)
      put "/api/v1/exams/#{own.id}/assignments", params: { batch_ids: [batch_b.id] }, headers: h, as: :json
      expect(response).to have_http_status(:forbidden)
      put "/api/v1/exams/#{own.id}/assignments", params: { student_ids: [in_b.id] }, headers: h, as: :json
      expect(response).to have_http_status(:forbidden)
      put "/api/v1/exams/#{own.id}/assignments", params: { grade_ids: [grade11.id] }, headers: h, as: :json
      expect(response).to have_http_status(:forbidden)
      put "/api/v1/exams/#{exam.id}/assignments", params: { batch_ids: [batch_a.id] }, headers: h, as: :json
      expect(response).to have_http_status(:forbidden)
    end

    it 'syncs the roster and notifies newly added students on a published exam' do
      world = publishable_exam(creator: admin, students: 1)
      post "/api/v1/exams/#{world[:exam].id}/publish", headers: auth_headers(admin)
      Notification.delete_all
      put "/api/v1/exams/#{world[:exam].id}/assignments", params: { batch_ids: [world[:batch].id, batch_a.id] },
                                                          headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:ok)
      expect(world[:exam].exam_students.count).to eq(3)
      expect(Notification.where(kind: 'exam_scheduled').pluck(:user_id)).to match_array(in_a.map(&:id))
      put "/api/v1/exams/#{world[:exam].id}/assignments", params: { batch_ids: [world[:batch].id] }, headers: auth_headers(admin), as: :json
      expect(world[:exam].exam_students.pluck(:student_id)).to match_array(world[:students].map(&:id))
    end

    it 'refuses cancelled and finished exams' do
      exam.update_columns(status: 'cancelled') # rubocop:disable Rails/SkipsModelValidations
      put "/api/v1/exams/#{exam.id}/assignments", params: { batch_ids: [batch_a.id] }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(422)
    end
  end

  describe 'GET /exams/:id/assignments' do
    it 'returns the stored rows' do
      exam.assignments.create!(assignable_type: 'Batch', assignable_id: batch_a.id)
      get "/api/v1/exams/#{exam.id}/assignments", headers: auth_headers(admin)
      expect(json[:data]).to include(batch_ids: [batch_a.id], rows: [include(type: 'Batch', label: batch_a.display_name)])
    end
  end

  describe 'GET /exams/:id/roster' do
    before do
      exam.assignments.create!(assignable_type: 'Grade', assignable_id: grade11.id)
      exam.assignments.create!(assignable_type: 'Batch', assignable_id: batch_a.id)
      exam.assignments.create!(assignable_type: 'User', assignable_id: in_a.first.id)
    end

    it 'resolves the final student list without duplicates, with batch, class and location', doc: 'exams_roster' do
      get "/api/v1/exams/#{exam.id}/roster", headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:meta]).to include(total: 3)
      row = json[:data].find { |r| r[:student_id] == in_a.first.id }
      expect(row).to include(name: in_a.first.name, batch: include(id: batch_a.id, name: 'A1'), grade: include(level: 11), location: { id: loc_a.id, name: 'Pune' },
                             on_roster: false, overrides: nil)
      expect(row[:via]).to match_array(%w[individual batch grade])
      expect(json[:data].find { |r| r[:student_id] == in_b.id }[:via]).to eq(['grade'])
    end

    it 'filters and paginates; inactive students are left out' do
      in_a.last.update!(active: false)
      get "/api/v1/exams/#{exam.id}/roster", params: { per_page: 1, page: 2 }, headers: auth_headers(admin)
      expect(json[:data].size).to eq(1)
      expect(json[:meta]).to include(total: 2, pages: 2)
      get "/api/v1/exams/#{exam.id}/roster", params: { batch_id: batch_b.id }, headers: auth_headers(admin)
      expect(json[:data].pluck(:student_id)).to eq([in_b.id])
      get "/api/v1/exams/#{exam.id}/roster", params: { q: in_a.first.username }, headers: auth_headers(admin)
      expect(json[:data].pluck(:student_id)).to eq([in_a.first.id])
    end

    it 'shows teachers only students of their batches' do
      own = create(:xb_exam, :scheduled, creator: teacher)
      own.assignments.create!(assignable_type: 'Grade', assignable_id: grade11.id)
      assign_teacher(teacher, batch_b)
      get "/api/v1/exams/#{own.id}/roster", headers: auth_headers(teacher)
      expect(json[:data].pluck(:student_id)).to eq([in_b.id])
    end

    it 'shows the stored roster with overrides once published' do
      world = publishable_exam(creator: admin, students: 2)
      post "/api/v1/exams/#{world[:exam].id}/publish", headers: auth_headers(admin)
      row = world[:exam].exam_students.find_by(student_id: world[:students].first.id)
      row.update!(compensatory_minutes: 10)
      get "/api/v1/exams/#{world[:exam].id}/roster", headers: auth_headers(admin)
      entry = json[:data].find { |r| r[:student_id] == row.student_id }
      expect(entry).to include(on_roster: true)
      expect(entry[:overrides]).to include(compensatory_minutes: 10, source: 'assignment')
    end
  end
end
# rubocop:enable Layout/LineLength, RSpec/MultipleMemoizedHelpers
