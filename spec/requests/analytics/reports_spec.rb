require 'rails_helper'

# Second exam (older, created by the teacher) on the same students:
#   roster S1..S5, attempted by S1 (C C = 8/8), S2 (C W = 3/8) and S5 (W W = -2/8); S3, S4 stayed away.
# Third exam (created by the OTHER teacher, 10 days ago): S1 only, C = 4/4.
RSpec.describe 'Batch, student and attendance reports', type: :request do
  let!(:world) { AnalyticsWorld.tiny }
  let!(:older_exam) do
    world.add_exam(title: 'Chapter Test 3', creator: world.teacher, days_ago: 5, roster: [1, 2, 3, 4, 5],
                   outcomes: { 1 => %w[C C], 2 => %w[C W], 5 => %w[W W] })
  end
  let(:admin_headers) { auth_headers(world.admin) }
  let(:teacher_headers) { auth_headers(world.teacher) }

  before do
    world.add_exam(title: 'Other Teacher Test', creator: world.other_teacher, days_ago: 10, roster: [1], outcomes: { 1 => %w[C] })
  end

  describe 'GET /analytics/batches/:batch_id' do
    it 'returns the exam trend, participation and the chapter heat map for batch A' do
      get "/api/v1/analytics/batches/#{world.batch(:a).id}", headers: teacher_headers
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data[:batch]).to include(name: 'Batch A', batch_type: 'regular', students: 4,
                                      location: { id: world.locations[:pune].id, name: 'Pune' })
      # The teacher created exam1 and older_exam (not exam3): oldest first.
      expect(data[:exams].pluck(:title)).to eq(['Chapter Test 3', 'NEET Mock 11'])
      older, newer = data[:exams]
      expect(older).to include(assigned: 4, attempted: 2, participation_rate: 50.0, participants: 2, avg_score: 5.5, highest: 8.0,
                               max_score: 8.0, avg_score_pct: 68.75)
      expect(newer).to include(assigned: 4, attempted: 4, participation_rate: 100.0, participants: 4, avg_score: 11.0, highest: 15.0,
                               max_score: 20.0, avg_score_pct: 55.0)
      expect(data[:participation_rate]).to eq(75.0)
      expect(data[:avg_score_pct]).to eq(59.58)
      cells = data[:heatmap][:cells].index_by { |c| data[:heatmap][:chapters].find { |ch| ch[:id] == c[:chapter_id] }[:name] }
      expect(cells['Kinematics']).to include(attempted: 12, correct: 11, accuracy: 91.67)
      expect(cells['Optics']).to include(attempted: 3, correct: 2, accuracy: 66.67)
      expect(cells['Organic']).to include(attempted: 5, correct: 2, accuracy: 40.0)
      expect(data[:heatmap][:exam_ids]).to contain_exactly(world.exam.id, older_exam.id)
    end

    it 'includes every exam for an admin and limits the heat map with ?exams=' do
      get "/api/v1/analytics/batches/#{world.batch(:a).id}?exams=1", headers: admin_headers
      expect(json[:data][:exams].size).to eq(3)
      expect(json[:data][:heatmap][:exam_ids]).to eq([world.exam.id])
    end

    it 'forbids teachers from batches that are not theirs, and students altogether' do
      get "/api/v1/analytics/batches/#{world.batch(:b).id}", headers: teacher_headers
      expect(response).to have_http_status(:forbidden)
      get "/api/v1/analytics/batches/#{world.batch(:a).id}", headers: auth_headers(world.student(1))
      expect(response).to have_http_status(:forbidden)
      get '/api/v1/analytics/batches/0', headers: admin_headers
      expect(response).to have_http_status(:not_found)
    end

    it 'exports the batch report to xlsx' do
      get "/api/v1/analytics/batches/#{world.batch(:a).id}?format=xlsx", headers: admin_headers
      expect(response.media_type).to eq(Exports::XlsxBuilder::XLSX_TYPE)
      expect(response.body[0, 2]).to eq('PK')
      expect(response.headers['Content-Disposition']).to include('batch-a-batch-report.xlsx')
    end
  end

  describe 'GET /analytics/heatmap' do
    it 'returns a chapter x batch matrix' do
      get '/api/v1/analytics/heatmap', params: { batch_ids: [world.batch(:a).id, world.batch(:b).id], exams: 5 }, headers: admin_headers
      expect(response).to have_http_status(:ok)
      data = json[:data]
      names = data[:chapters].to_h { |c| [c[:id], c[:name]] }
      cell = ->(batch, chapter) { data[:cells].find { |c| c[:batch_id] == world.batch(batch).id && names[c[:chapter_id]] == chapter } }
      expect(cell.call(:a, 'Kinematics')).to include(attempted: 13, correct: 12, accuracy: 92.31) # admin: includes exam 3
      expect(cell.call(:b, 'Kinematics')).to include(attempted: 8, correct: 3, accuracy: 37.5)
      expect(cell.call(:b, 'Optics')).to include(attempted: 2, correct: 0, accuracy: 0.0)
      expect(cell.call(:b, 'Organic')).to include(attempted: 4, correct: 4, accuracy: 100.0)
      expect(data[:batches].pluck(:name)).to eq(['Batch A', 'Batch B'])
      expect(data[:chapters].first).to include(:subject, :section)
    end

    it 'validates input and permissions' do
      get '/api/v1/analytics/heatmap', headers: admin_headers
      expect(response).to have_http_status(422)
      get '/api/v1/analytics/heatmap', params: { batch_ids: [world.batch(:a).id, world.batch(:b).id] }, headers: teacher_headers
      expect(response).to have_http_status(:forbidden)
      get '/api/v1/analytics/heatmap', params: { batch_ids: [world.batch(:a).id] }, headers: teacher_headers
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'GET /analytics/students/:student_id' do
    it 'returns every exam with score %, rank, percentile, trend, chapters and attendance' do
      get "/api/v1/analytics/students/#{world.student(1).id}", headers: admin_headers
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data[:student]).to include(name: 'Student 1', roll_number: 'R001')
      expect(data[:exams].pluck(:title)).to eq(['Other Teacher Test', 'Chapter Test 3', 'NEET Mock 11'])
      expect(data[:exams].pluck(:score_pct)).to eq([100.0, 100.0, 75.0])
      newest = data[:exams].last
      expect(newest).to include(score: 15.0, max_score: 20.0, rank_overall: 1, rank_batch: 1, percentile: 90.0)
      expect(newest[:batch_avg_pct]).to eq(55.0)
      expect(data[:exams][1][:batch_avg_pct]).to eq(68.75)
      expect(data[:summary]).to eq(exams_taken: 3, avg_score_pct: 91.67, best_score_pct: 100.0, latest_score_pct: 75.0)
      expect(data[:trend]).to include(direction: 'down', points: [100.0, 100.0, 75.0], delta: -25.0)
      # Kinematics: exam3 C, older_exam C C, exam1 C C = 5/5 -> strong; Optics (1 question) and Organic (2) are below the sample size
      kin = data[:chapters].find { |c| c[:name] == 'Kinematics' }
      expect(kin).to include(attempted: 5, correct: 5, accuracy: 100.0, rating: 'strong')
      expect(data[:chapters].find { |c| c[:name] == 'Optics' }[:rating]).to eq('insufficient')
      expect(data[:strong_chapters].pluck(:name)).to eq(['Kinematics'])
      expect(data[:weak_chapters]).to eq([])
      expect(data[:topics].pluck(:name)).to include('Velocity', 'Lenses', 'Alkanes')
      expect(data[:attendance]).to eq(assigned: 3, attempted: 3, absent: 0, rate: 100.0)
    end

    it 'shows weak chapters and absences' do
      get "/api/v1/analytics/students/#{world.student(5).id}", headers: admin_headers
      data = json[:data]
      # S5: exam1 Q1 C Q2 W | Q3 W | Q4 W-> no: S5 = C W W C C ; older_exam W W
      kin = data[:chapters].find { |c| c[:name] == 'Kinematics' }
      expect(kin).to include(attempted: 4, correct: 1, accuracy: 25.0, rating: 'weak')
      expect(data[:weak_chapters].pluck(:name)).to eq(['Kinematics'])
      get "/api/v1/analytics/students/#{world.student(3).id}", headers: admin_headers
      expect(json[:data][:attendance]).to eq(assigned: 2, attempted: 1, absent: 1, rate: 50.0)
    end

    it 'shows a teacher only their own exams and their own batches' do
      get "/api/v1/analytics/students/#{world.student(1).id}", headers: teacher_headers
      expect(json[:data][:exams].pluck(:title)).to eq(['Chapter Test 3', 'NEET Mock 11'])
      expect(json[:data][:attendance]).to include(assigned: 2)
      get "/api/v1/analytics/students/#{world.student(5).id}", headers: teacher_headers
      expect(response).to have_http_status(:forbidden)
      get "/api/v1/analytics/students/#{world.student(1).id}", headers: auth_headers(world.student(1))
      expect(response).to have_http_status(:forbidden)
    end

    it '404s for a staff user id' do
      get "/api/v1/analytics/students/#{world.teacher.id}", headers: admin_headers
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'GET /analytics/attendance' do
    it 'returns assigned vs attempted per student and per batch' do
      get "/api/v1/analytics/attendance?batch_id=#{world.batch(:a).id}", headers: admin_headers
      expect(response).to have_http_status(:ok)
      data = json[:data]
      # exams 1 (S1-S4 all attempted) and 2 (S1, S2 attempted; S3, S4 absent) and 3 (S1)
      expect(data[:batches]).to eq([{ id: world.batch(:a).id, name: 'Batch A', batch_type: 'regular', location: 'Pune', students: 4,
                                      exams: 3, assigned: 9, attempted: 7, absent: 2, participation_rate: 77.78 }])
      by_name = data[:students].index_by { |s| s[:student][:name] }
      expect(by_name['Student 1']).to include(assigned: 3, attempted: 3, absent: 0, rate: 100.0)
      expect(by_name['Student 3']).to include(assigned: 2, attempted: 1, absent: 1, rate: 50.0)
      expect(json[:meta]).to include(total: 4, page: 1)
    end

    it 'filters by date range and respects teacher scope' do
      from = 7.days.ago.to_date.iso8601
      get "/api/v1/analytics/attendance?batch_id=#{world.batch(:a).id}&from=#{from}", headers: admin_headers
      expect(json[:data][:batches].first).to include(exams: 2, assigned: 8, attempted: 6)
      to = 4.days.ago.to_date.iso8601
      get "/api/v1/analytics/attendance?batch_id=#{world.batch(:a).id}&from=#{from}&to=#{to}", headers: admin_headers
      expect(json[:data][:batches].first).to include(exams: 1, assigned: 4, attempted: 2)

      get '/api/v1/analytics/attendance', headers: teacher_headers
      expect(json[:data][:batches].pluck(:name)).to eq(['Batch A'])
      expect(json[:data][:batches].first).to include(exams: 2, assigned: 8) # exam3 belongs to the other teacher
      get "/api/v1/analytics/attendance?batch_id=#{world.batch(:b).id}", headers: teacher_headers
      expect(response).to have_http_status(:forbidden)
      get '/api/v1/analytics/attendance?from=yesterday', headers: admin_headers
      expect(response).to have_http_status(422)
    end

    it 'lists all batches for an admin and paginates students' do
      get '/api/v1/analytics/attendance?per_page=3&page=2', headers: admin_headers
      expect(json[:data][:batches].size).to eq(3)
      expect(json[:data][:students].size).to eq(3)
      expect(json[:meta]).to include(page: 2, per_page: 3, total: 10, pages: 4)
    end
  end
end
