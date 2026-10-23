require 'rails_helper'

# rubocop:disable RSpec/IndexedLet, RSpec/LetSetup, RSpec/MessageSpies, RSpec/MultipleMemoizedHelpers

RSpec.describe 'Students and teachers', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:teacher_user) }
  let(:student) { create(:student_user) }
  let(:pune) { create(:location, name: 'Pune') }
  let(:class11) { create(:grade, level: 11) }
  let(:class12) { create(:grade, level: 12) }
  let(:course11) { create(:course, location: pune, grade: class11, name: 'JEE 11') }
  let(:course12) { create(:course, location: pune, grade: class12, name: 'JEE 12') }
  let!(:batch_a) { create(:batch, course: course11, name: 'A', batch_type: 'regular') }
  let!(:batch_b) { create(:batch, course: course11, name: 'B', batch_type: 'regular') }
  let!(:batch12) { create(:batch, course: course12, name: 'A', batch_type: 'regular') }

  describe 'student filters' do
    let(:mumbai) { create(:location, name: 'Mumbai') }
    let(:integrated12) { create(:course, location: mumbai, grade: class12, has_batch_types: true, batch_types: ['integrated']) }
    let!(:batch_m) { create(:batch, course: integrated12, name: 'PCM', batch_type: 'integrated') }
    let!(:empty_batch) { create(:batch, course: course12, name: 'Nobody here', batch_type: 'regular') }
    let!(:in_a) { create(:student_user, batch: batch_a, name: 'In A') }
    let!(:in_b) { create(:student_user, batch: batch_b, name: 'In B') }
    let!(:in_m) { create(:student_user, batch: batch_m, name: 'In M') }

    it 'accepts several values per filter and a batch type' do
      get '/api/v1/students', params: { location_id: "#{pune.id},#{mumbai.id}" }, headers: auth_headers(admin)
      expect(json[:data].pluck(:name)).to contain_exactly('In A', 'In B', 'In M')
      get '/api/v1/students', params: { batch_id: [batch_a.id, batch_m.id].join(',') }, headers: auth_headers(admin)
      expect(json[:data].pluck(:name)).to contain_exactly('In A', 'In M')
      get '/api/v1/students', params: { batch_type: 'integrated' }, headers: auth_headers(admin)
      expect(json[:data].pluck(:name)).to eq(['In M'])
      get '/api/v1/students', params: { batch_type: 'regular,integrated', grade_id: class12.id }, headers: auth_headers(admin)
      expect(json[:data].pluck(:name)).to eq(['In M'])
    end

    describe 'GET /api/v1/students/facets' do
      it 'offers only values that have students, with counts' do
        get '/api/v1/students/facets', headers: auth_headers(admin)
        expect(response).to have_http_status(:ok)
        data = json[:data]
        expect(data[:locations]).to eq([{ id: mumbai.id, name: 'Mumbai', count: 1 }, { id: pune.id, name: 'Pune', count: 2 }])
        expect(data[:grades].pluck(:level)).to eq([11, 12])
        expect(data[:batch_types]).to eq([{ value: 'integrated', count: 1 }, { value: 'regular', count: 2 }])
        expect(data[:batches].pluck(:id)).to contain_exactly(batch_a.id, batch_b.id, batch_m.id) # not the empty batch
        expect(data[:batches].find { |b| b[:id] == batch_m.id }).to include(name: 'PCM', batch_type: 'integrated', location: { id: mumbai.id, name: 'Mumbai' }, count: 1)
      end

      it 'narrows each list by the other filters but keeps the chosen values listed' do
        get '/api/v1/students/facets', params: { location_id: pune.id }, headers: auth_headers(admin)
        data = json[:data]
        expect(data[:locations].pluck(:name)).to eq(%w[Mumbai Pune]) # its own filter is ignored
        expect(data[:grades].pluck(:level)).to eq([11])
        expect(data[:batch_types].pluck(:value)).to eq(['regular'])
        expect(data[:batches].pluck(:id)).to contain_exactly(batch_a.id, batch_b.id)
      end

      it 'follows the status filter and leaves out inactive students' do
        in_m.update!(active: false)
        get '/api/v1/students/facets', params: { active: 'true' }, headers: auth_headers(admin)
        expect(json[:data][:locations].pluck(:name)).to eq(['Pune'])
      end

      it 'counts only a teacher\'s own students and is closed to students' do
        teacher.teacher_batches.create!(batch: batch_a)
        get '/api/v1/students/facets', headers: auth_headers(teacher)
        expect(json[:data][:batches].pluck(:id)).to eq([batch_a.id])
        expect(json[:data][:locations].pluck(:name)).to eq(['Pune'])
        get '/api/v1/students/facets', headers: auth_headers(student)
        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  describe 'GET /api/v1/students' do
    let!(:in_a) { create(:student_user, batch: batch_a, name: 'In A') }
    let!(:in_b) { create(:student_user, batch: batch_b, name: 'In B') }

    it 'lists every student for admins, never teachers or admins', doc: 'students_index' do
      get '/api/v1/students', headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data].pluck(:name)).to contain_exactly('In A', 'In B')
      expect(json[:meta]).to include(total: 2)
    end

    it 'limits teachers to their assigned batches' do
      teacher.teacher_batches.create!(batch: batch_a)
      get '/api/v1/students', headers: auth_headers(teacher)
      expect(json[:data].pluck(:name)).to eq(['In A'])
      get '/api/v1/students', params: { batch_id: batch_b.id }, headers: auth_headers(teacher)
      expect(json[:data]).to be_empty
    end

    it 'denies students' do
      get '/api/v1/students', headers: auth_headers(student)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'GET /api/v1/teachers' do
    it 'lists teachers for staff with their assignments' do
      physics = create(:subject, name: 'Physics')
      teacher.teacher_subjects.create!(subject: physics)
      get '/api/v1/teachers', headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data].pluck(:id)).to eq([teacher.id])
      expect(json[:data].first[:teacher][:subject_ids]).to eq([physics.id])
      get '/api/v1/teachers', headers: auth_headers(student)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST /api/v1/students/move' do
    let!(:s1) { create(:student_user, batch: batch_a, roll_number: '1') }
    let!(:s2) { create(:student_user, batch: batch_a, roll_number: '2') }

    it 'moves students, keeps history, syncs rosters and audits', doc: 'students_move' do
      expect(Exams::SyncRoster).to receive(:call).with(student: s1)
      expect(Exams::SyncRoster).to receive(:call).with(student: s2)
      post '/api/v1/students/move', params: { student_ids: [s1.id, s2.id], batch_id: batch_b.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(moved: 2, unchanged: 0, student_ids: contain_exactly(s1.id, s2.id))
      expect(json[:data][:batch]).to include(id: batch_b.id, name: 'B', student_count: 2)
      expect(s1.reload.student_profile.batch_id).to eq(batch_b.id)
      history = s1.student_profile.batch_enrollments.order(:id)
      expect(history.pluck(:batch_id)).to eq([batch_a.id, batch_b.id])
      expect(history.first.ended_on).to eq(Date.current)
      expect(history.last.ended_on).to be_nil
      logs = AuditLog.where(action: 'students.move')
      expect(logs.count).to eq(2)
      expect(logs.find_by(auditable_id: s1.id).changeset).to eq('student.batch_id' => [batch_a.id, batch_b.id])
    end

    it 'counts students already in the target batch as unchanged' do
      post '/api/v1/students/move', params: { student_ids: [s1.id], batch_id: batch_a.id }, headers: auth_headers(admin)
      expect(json[:data]).to include(moved: 0, unchanged: 1)
      expect(s1.student_profile.batch_enrollments.count).to eq(1)
    end

    it 'validates input and is all-or-nothing' do
      post '/api/v1/students/move', params: { student_ids: [], batch_id: batch_b.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      post '/api/v1/students/move', params: { student_ids: [s1.id], batch_id: 0 }, headers: auth_headers(admin)
      expect(json[:errors]).to eq(['The target batch does not exist.'])
      post '/api/v1/students/move', params: { student_ids: [s1.id, teacher.id], batch_id: batch_b.id }, headers: auth_headers(admin)
      expect(json[:errors].first).to include('Not students')
      create(:student_user, batch: batch_b, roll_number: '2')
      post '/api/v1/students/move', params: { student_ids: [s1.id, s2.id], batch_id: batch_b.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include(s2.name, 'Roll number has already been taken')
      expect(s1.reload.student_profile.batch_id).to eq(batch_a.id)
      expect(AuditLog.where(action: 'students.move')).to be_empty
    end

    it 'refuses inactive students' do
      s1.update!(active: false)
      post '/api/v1/students/move', params: { student_ids: [s1.id], batch_id: batch_b.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'is admin only' do
      post '/api/v1/students/move', params: { student_ids: [s1.id], batch_id: batch_b.id }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      expect(s1.reload.student_profile.batch_id).to eq(batch_a.id)
    end
  end

  describe 'POST /api/v1/students/promote' do
    let!(:s1) { create(:student_user, batch: batch_a, roll_number: '1') }
    let!(:s2) { create(:student_user, batch: batch_a, roll_number: '2') }
    let!(:gone) { create(:student_user, batch: batch_a, roll_number: '3').tap { |u| u.update!(active: false) } }

    it 'promotes every active student of the batch', doc: 'students_promote' do
      expect(Exams::SyncRoster).to receive(:call).twice
      post '/api/v1/students/promote', params: { from_batch_id: batch_a.id, to_batch_id: batch12.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(moved: 2)
      expect(json[:data][:batch]).to include(id: batch12.id, student_count: 2)
      expect(s1.reload.student_profile.batch_id).to eq(batch12.id)
      expect(gone.reload.student_profile.batch_id).to eq(batch_a.id)
      expect(s1.student_profile.batch_enrollments.order(:id).pluck(:batch_id)).to eq([batch_a.id, batch12.id])
      expect(AuditLog.where(action: 'students.promote').count).to eq(2)
    end

    it 'promotes only the chosen students' do
      post '/api/v1/students/promote', params: { from_batch_id: batch_a.id, to_batch_id: batch12.id, student_ids: [s1.id] },
                                       headers: auth_headers(admin)
      expect(json[:data][:student_ids]).to eq([s1.id])
      expect(s2.reload.student_profile.batch_id).to eq(batch_a.id)
    end

    it 'validates the batches and student selection' do
      post '/api/v1/students/promote', params: { from_batch_id: batch_a.id, to_batch_id: batch_b.id }, headers: auth_headers(admin)
      expect(json[:errors].first).to include('higher class')
      post '/api/v1/students/promote', params: { from_batch_id: batch_a.id, to_batch_id: batch_a.id }, headers: auth_headers(admin)
      expect(json[:errors].first).to include('same')
      post '/api/v1/students/promote', params: { from_batch_id: 0, to_batch_id: batch12.id }, headers: auth_headers(admin)
      expect(json[:errors]).to eq(['The source batch does not exist.'])
      post '/api/v1/students/promote', params: { from_batch_id: batch_a.id, to_batch_id: batch12.id, student_ids: [student.id] },
                                       headers: auth_headers(admin)
      expect(json[:errors].first).to include('not (active) in the source batch')
      post '/api/v1/students/promote', params: { from_batch_id: batch_b.id, to_batch_id: batch12.id }, headers: auth_headers(admin)
      expect(json[:errors].first).to include('no active students')
    end

    it 'is admin only' do
      post '/api/v1/students/promote', params: { from_batch_id: batch_a.id, to_batch_id: batch12.id }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end
  end
end

# rubocop:enable RSpec/IndexedLet, RSpec/LetSetup, RSpec/MessageSpies, RSpec/MultipleMemoizedHelpers
