require 'rails_helper'

# rubocop:disable RSpec/MultipleDescribes, RSpec/MultipleMemoizedHelpers

RSpec.describe 'Attendance registers', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:subject_physics) { create(:subject, name: 'Physics') }
  let(:batch) { create(:batch, name: 'PCM') }
  let(:teacher) { create(:teacher_user) }
  let(:student_a) { create(:student_user, batch: batch, roll_number: '2') }
  let(:student_b) { create(:student_user, batch: batch, roll_number: '1') }
  let(:today) { Time.zone.today.iso8601 }

  before do
    batch.subjects << subject_physics
    student_a
    student_b
  end

  # Makes the teacher teach physics in the batch's class, the way an admin does it on the users and teaching pages.
  def make_teacher_of(batch)
    SubjectGrade.find_or_create_by!(subject: subject_physics, grade: batch.course.grade)
    patch "/api/v1/users/#{teacher.id}", params: { also_teaches: true, subject_ids: [subject_physics.id] }, headers: auth_headers(admin),
                                         as: :json
    post '/api/v1/teaching_assignments', headers: auth_headers(admin), as: :json,
                                         params: { subject_id: subject_physics.id, course_id: batch.course.id, teacher_id: teacher.id }
    expect(response).to have_http_status(:ok)
  end

  describe 'GET /api/v1/attendance/students' do
    it 'lists the batch students by roll number, with no status until a register is taken' do
      get '/api/v1/attendance/students', params: { batch_id: batch.id, date: today }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data][:taken]).to be(false)
      expect(json[:data][:students].pluck(:id, :status)).to eq([[student_b.id, nil], [student_a.id, nil]])
    end

    it 'lets a teacher open a batch they teach, and no other' do
      make_teacher_of(batch)
      get '/api/v1/attendance/students', params: { batch_id: batch.id, date: today }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:ok)

      other = create(:batch, course: create(:course), name: 'Other')
      get '/api/v1/attendance/students', params: { batch_id: other.id, date: today }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end

    it 'is closed to students' do
      get '/api/v1/attendance/students', params: { batch_id: batch.id }, headers: auth_headers(student_a)
      expect(response).to have_http_status(:forbidden)
    end

    it 'rejects an unknown session' do
      get '/api/v1/attendance/students', params: { batch_id: batch.id, date: today, period: 'evening' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe 'PUT /api/v1/attendance/students' do
    let(:body) do
      { batch_id: batch.id, date: today, period: 'morning',
        records: [{ user_id: student_a.id, status: 'present' }, { user_id: student_b.id, status: 'late' }] }
    end

    it 'saves the register, then shows the statuses on the next read' do
      put '/api/v1/attendance/students', params: body, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:ok)
      expect(json[:data][:saved]).to eq(2)

      get '/api/v1/attendance/students', params: { batch_id: batch.id, date: today }, headers: auth_headers(admin)
      expect(json[:data][:taken]).to be(true)
      expect(json[:data][:students].pluck(:status)).to eq(%w[late present])
    end

    it 'updates a register instead of duplicating it' do
      put '/api/v1/attendance/students', params: body, headers: auth_headers(admin), as: :json
      body[:records][0][:status] = 'absent'
      put '/api/v1/attendance/students', params: body, headers: auth_headers(admin), as: :json
      expect(AttendanceSession.count).to eq(1)
      expect(AttendanceRecord.find_by(user_id: student_a.id).status).to eq('absent')
    end

    it 'refuses a student who is not in the batch' do
      outsider = create(:student_user, batch: create(:batch, course: create(:course), name: 'Other'))
      body[:records] << { user_id: outsider.id, status: 'present' }
      put '/api/v1/attendance/students', params: body, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(AttendanceSession.count).to eq(0)
    end

    it 'refuses an unknown status' do
      body[:records][0][:status] = 'sleeping'
      put '/api/v1/attendance/students', params: body, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(AttendanceRecord.count).to eq(0)
    end

    it 'lets a teacher save for a batch they teach' do
      make_teacher_of(batch)
      put '/api/v1/attendance/students', params: body, headers: auth_headers(teacher), as: :json
      expect(response).to have_http_status(:ok)
      expect(AttendanceSession.last.taken_by).to eq(teacher)
    end
  end

  describe 'teacher attendance' do
    let(:marks) { { date: today, records: [{ user_id: teacher.id, status: 'present' }] } }

    it 'lets an admin mark each teacher once a day' do
      put '/api/v1/attendance/teachers', params: marks, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:ok)
      get '/api/v1/attendance/teachers', params: { date: today }, headers: auth_headers(admin)
      expect(json[:data][:teachers].find { |t| t[:id] == teacher.id }[:status]).to eq('present')
    end

    it 'is closed to teachers, even to read' do
      get '/api/v1/attendance/teachers', params: { date: today }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      put '/api/v1/attendance/teachers', params: marks, headers: auth_headers(teacher), as: :json
      expect(response).to have_http_status(:forbidden)
    end
  end
end

RSpec.describe 'Attendance report for a student', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:batch) { create(:batch, name: 'PCM') }
  let!(:student) { create(:student_user, batch: batch, roll_number: '1') }

  it 'counts the student marks across the batch registers, most recent first' do
    s1 = AttendanceSession.create!(batch: batch, date: Date.new(2026, 11, 2), period: 'morning', taken_by: admin)
    s2 = AttendanceSession.create!(batch: batch, date: Date.new(2026, 11, 3), period: 'morning', taken_by: admin)
    AttendanceRecord.create!(attendance_session: s1, user: student, status: 'present')
    AttendanceRecord.create!(attendance_session: s2, user: student, status: 'late')
    get "/api/v1/attendance/students/#{student.id}/report", headers: auth_headers(admin)
    expect(response).to have_http_status(:ok)
    expect(json[:data][:counts]).to eq(present: 1, absent: 0, late: 1, excused: 0)
    expect(json[:data][:present_pct]).to eq(100.0)
    expect(json[:data][:recent].first).to eq(date: '2026-11-03', period: 'morning', status: 'late')
  end

  it 'is empty for a student with no registers yet' do
    get "/api/v1/attendance/students/#{student.id}/report", headers: auth_headers(admin)
    expect(json[:data][:total]).to eq(0)
    expect(json[:data][:present_pct]).to be_nil
  end
end

# rubocop:enable RSpec/MultipleDescribes, RSpec/MultipleMemoizedHelpers

RSpec.describe 'Attendance export', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:batch) { create(:batch, name: 'PCM') }
  let!(:student) { create(:student_user, batch: batch, roll_number: '7') }

  it 'lists the marks of the batch between the two dates, as CSV' do
    session = AttendanceSession.create!(batch: batch, date: Date.new(2026, 11, 10), period: 'morning', taken_by: admin)
    AttendanceRecord.create!(attendance_session: session, user: student, status: 'late')
    AttendanceSession.create!(batch: batch, date: Date.new(2026, 12, 1), period: 'morning', taken_by: admin)
    get '/api/v1/attendance/export', params: { batch_id: batch.id, from: '2026-11-01', to: '2026-11-30' }, headers: auth_headers(admin)
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq('text/csv')
    expect(response.headers['Content-Disposition']).to include('attendance-pcm-2026-11-01-2026-11-30.csv')
    rows = CSV.parse(response.body)
    expect(rows.first).to eq(['Batch', 'Date', 'Session', 'Student', 'Roll number', 'Mark'])
    expect(rows.drop(1)).to eq([['PCM', '2026-11-10', 'morning', student.name, '7', 'late']])
  end

  it 'gives only the headers when nothing was marked in the period' do
    get '/api/v1/attendance/export', params: { batch_id: batch.id, from: '2026-11-01', to: '2026-11-02' }, headers: auth_headers(admin)
    expect(CSV.parse(response.body)).to eq([['Batch', 'Date', 'Session', 'Student', 'Roll number', 'Mark']])
  end

  it 'refuses a range that ends before it starts' do
    get '/api/v1/attendance/export', params: { batch_id: batch.id, from: '2026-11-30', to: '2026-11-01' }, headers: auth_headers(admin)
    expect(response).to have_http_status(:unprocessable_content)
  end
end
