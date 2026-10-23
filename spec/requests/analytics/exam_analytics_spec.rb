# rubocop:disable RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Exam analytics API', type: :request do
  let!(:world) { AnalyticsWorld.tiny(absent: 2, in_progress: 1) }
  let(:exam) { world.exam }
  let(:admin) { world.admin }
  let(:teacher) { world.teacher }
  let(:base) { "/api/v1/exams/#{exam.id}/analytics" }

  describe 'permissions' do
    let(:urls) do
      [
        "#{base}/summary", "#{base}/breakdown?level=question", "#{base}/rank_list",
        "#{base}/questions/#{world.eq(1).id}/students"
      ]
    end

    it 'rejects anonymous callers' do
      urls.each do |url|
        get url
        expect(response).to have_http_status(:unauthorized)
      end
    end

    it 'rejects students' do
      student_headers = auth_headers(world.student(1))
      urls.each do |url|
        get url, headers: student_headers
        expect(response).to have_http_status(:forbidden)
      end
    end

    it 'lets a teacher see only exams they created' do
      other = auth_headers(world.other_teacher)
      owner = auth_headers(teacher)
      urls.each do |url|
        get url, headers: other
        expect(response).to have_http_status(:forbidden)
        get url, headers: owner
        expect(response).to have_http_status(:ok)
      end
    end

    it 'lets an admin see any exam' do
      exam.update!(creator: world.other_teacher)
      get "#{base}/summary", headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
    end

    it 'returns 404 for an unknown exam and 422 for bad filters' do
      get '/api/v1/exams/0/analytics/summary', headers: auth_headers(admin)
      expect(response).to have_http_status(:not_found)
      get "#{base}/summary?batch_type=Not%20Valid", headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      get "#{base}/breakdown?level=nope", headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end
  end

  describe 'GET summary' do
    it 'returns roster counts, stats, histogram and comparisons' do
      get "#{base}/summary?group_by=batch", headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data[:roster]).to eq(assigned: 13, started: 11, submitted: 9, auto_submitted: 1, in_progress: 1, not_started: 2, absent: 2)
      expect(data[:scores]).to include(participants: 10, highest: 15.0, lowest: 2.0, mean: 7.7, median: 7.0, std_dev: 4.29, max_score: 20.0)
      expect(data[:histogram][:buckets].size).to eq(10)
      expect(data[:comparisons].pluck(:name)).to eq(['Batch A', 'Batch B', 'Batch C'])
      expect(data[:exam]).to include(id: exam.id, title: 'NEET Mock 11', total_marks: 20.0)
    end

    it 'applies filters' do
      get "#{base}/summary?batch_type=regular&location_id=#{world.locations[:pune].id}", headers: auth_headers(admin)
      expect(json[:data][:scores][:participants]).to eq(4)
      expect(json[:data][:roster][:assigned]).to eq(7)
    end

    it 'lists absent students (paginated) and exports the list' do
      get "#{base}/summary?list=absent", headers: auth_headers(admin)
      expect(json[:data].pluck(:status)).to eq(%w[not_started not_started])
      expect(json[:data].map { |r| r[:student][:name] }).to eq(['Absent 1', 'Absent 2'])
      expect(json[:meta]).to include(page: 1, total: 2)
      get "#{base}/summary?list=submitted&per_page=5", headers: auth_headers(admin)
      expect(json[:data].size).to eq(5)
      expect(json[:meta]).to include(total: 9, pages: 2)
      get "#{base}/summary?list=started&batch_id=#{world.batch(:b).id}", headers: auth_headers(admin)
      expect(json[:data].pluck(:score)).to contain_exactly(10.0, 7.0, 6.0)

      get "#{base}/summary?list=absent&format=xlsx", headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq(Exports::XlsxBuilder::XLSX_TYPE)
      expect(response.headers['Content-Disposition']).to include('attachment', '.xlsx')
      expect(response.body[0, 2]).to eq('PK')
    end

    it 'rejects an unknown list' do
      get "#{base}/summary?list=ghosts", headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end

    it 'limits a teacher to their batches in people lists but not in aggregates' do
      get "#{base}/summary?list=started", headers: auth_headers(teacher)
      expect(json[:data].size).to eq(5) # Batch A: S1-S4 + the running student
      expect(json[:data].map { |r| r[:batch][:name] }.uniq).to eq(['Batch A'])
      get "#{base}/summary", headers: auth_headers(teacher)
      expect(json[:data][:scores][:participants]).to eq(10)
    end
  end

  describe 'GET breakdown' do
    it 'returns the question level with indices, flags and previews' do
      get "#{base}/breakdown?level=question", headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      items = json[:data][:items]
      expect(json[:data]).to include(level: 'question', examinees: 10)
      expect(items.pluck(:difficulty_index)).to eq([0.6, 0.5, 0.2, 0.6, 0.4])
      expect(items.pluck(:discrimination_index)).to eq([1.0, 0.667, 0.667, -0.667, 0.667])
      expect(items[3][:flags]).to eq(['negative_discrimination'])
      expect(items[0][:question]).to include(correct_options: ['A'], answer_type: 'single')
    end

    it 'returns chapter level by default' do
      get "#{base}/breakdown?batch_id=#{world.batch(:c).id}", headers: auth_headers(admin)
      expect(json[:data][:level]).to eq('chapter')
      expect(json[:data][:examinees]).to eq(3)
    end

    it 'exports xlsx and pdf' do
      get "#{base}/breakdown?level=question&format=xlsx", headers: auth_headers(admin)
      expect(response.media_type).to eq(Exports::XlsxBuilder::XLSX_TYPE)
      expect(response.body[0, 2]).to eq('PK')
      get "#{base}/breakdown?level=chapter&format=pdf", headers: auth_headers(admin)
      expect(response.media_type).to eq('application/pdf')
      expect(response.body[0, 4]).to eq('%PDF')
      expect(response.headers['Content-Disposition']).to include('.pdf')
      get "#{base}/breakdown?format=docx", headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end
  end

  describe 'GET question students' do
    let(:url) { "#{base}/questions/#{world.eq(3).id}/students" }

    it 'lists who attempted the question with choice, outcome, marks and time' do
      get url, headers: auth_headers(admin)
      rows = json[:data]
      expect(rows.size).to eq(7)
      expect(json[:meta]).to include(total: 7)
      s3 = rows.find { |r| r[:student][:name] == 'Student 3' }
      expect(s3).to include(selected_options: ['A'], outcome: 'wrong', marks_awarded: -1.0, time_spent_seconds: 90)
      expect(s3[:student]).to include(roll_number: 'R003')
      expect(s3[:batch][:name]).to eq('Batch A')
      s1 = rows.find { |r| r[:student][:name] == 'Student 1' }
      expect(s1).to include(selected_options: ['C'], outcome: 'correct', marks_awarded: 4.0)
    end

    it 'filters by outcome, batch and location' do
      get "#{url}?outcome=wrong", headers: auth_headers(admin)
      expect(json[:data].pluck(:outcome).uniq).to eq(['wrong'])
      expect(json[:data].size).to eq(5)
      get "#{url}?outcome=skipped", headers: auth_headers(admin)
      expect(json[:data].size).to eq(3)
      get "#{url}?outcome=all", headers: auth_headers(admin)
      expect(json[:data].size).to eq(10)
      get "#{url}?outcome=wrong&batch_id=#{world.batch(:b).id}", headers: auth_headers(admin)
      expect(json[:data].map { |r| r[:student][:name] }).to eq(['Student 5', 'Student 7'])
      get "#{url}?location_id=#{world.locations[:mumbai].id}&outcome=all&sort=time&dir=desc", headers: auth_headers(admin)
      expect(json[:data].pluck(:time_spent_seconds)).to eq([90, 90, 10])
      get "#{url}?outcome=maybe", headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end

    it 'shows the numeric answer for numerical questions' do
      get "#{base}/questions/#{world.eq(5).id}/students?outcome=wrong", headers: auth_headers(admin)
      expect(json[:data].first).to include(numeric_value: 41.0, selected_options: [])
    end

    it 'exports xlsx and csv' do
      get "#{url}?format=xlsx", headers: auth_headers(admin)
      expect(response.media_type).to eq(Exports::XlsxBuilder::XLSX_TYPE)
      get "#{url}?format=csv&outcome=wrong", headers: auth_headers(admin)
      expect(response.media_type).to eq('text/csv')
      lines = response.body.lines
      expect(lines.first).to include('Student,Roll no.')
      expect(lines.size).to eq(6)
    end

    it 'limits a teacher to students of their batches' do
      get "#{url}?outcome=all", headers: auth_headers(teacher)
      expect(json[:data].size).to eq(4)
    end

    it '404s for a question of another exam' do
      other = create(:an_exam_question)
      get "#{base}/questions/#{other.id}/students", headers: auth_headers(admin)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'GET rank_list' do
    it 'returns the paginated rank list' do
      get "#{base}/rank_list", headers: auth_headers(admin)
      rows = json[:data]
      expect(rows.pluck(:rank_overall)).to eq([1, 1, 3, 4, 4, 4, 7, 7, 9, 9])
      expect(rows.first).to include(score: 15.0, max_score: 20.0, score_pct: 75.0, percentile: 90.0, rank_batch: 1, rank_location: 1)
      expect(rows.first[:student]).to include(roll_number: 'R001')
      expect(rows.first[:batch]).to include(name: 'Batch A', batch_type: 'regular')
      expect(rows.first[:location][:name]).to eq('Pune')
      expect(rows.find { |r| r[:student][:name] == 'Student 7' }[:attempt_status]).to eq('auto_submitted')
      expect(json[:meta]).to include(total: 10, pages: 1)
    end

    it 'filters, searches, sorts and tops' do
      get "#{base}/rank_list?batch_type=standard", headers: auth_headers(admin)
      expect(json[:data].size).to eq(3)
      get "#{base}/rank_list?q=student 1", headers: auth_headers(admin)
      expect(json[:data].map { |r| r[:student][:name] }).to contain_exactly('Student 1', 'Student 10')
      get "#{base}/rank_list?q=R005", headers: auth_headers(admin)
      expect(json[:data].size).to eq(1)
      get "#{base}/rank_list?sort=name&dir=desc&per_page=3&page=2", headers: auth_headers(admin)
      expect(json[:data].size).to eq(3)
      expect(json[:meta]).to include(page: 2, per_page: 3, total: 10, pages: 4)
      get "#{base}/rank_list?top=3", headers: auth_headers(admin)
      expect(json[:data].pluck(:rank_overall)).to eq([1, 1, 3])
      expect(json).not_to have_key(:meta)
    end

    it 'restricts a teacher to their batches' do
      get "#{base}/rank_list", headers: auth_headers(teacher)
      expect(json[:data].size).to eq(4)
    end

    it 'exports xlsx and pdf' do
      get "#{base}/rank_list?format=xlsx", headers: auth_headers(admin)
      expect(response.media_type).to eq(Exports::XlsxBuilder::XLSX_TYPE)
      expect(response.headers['Content-Disposition']).to include('rank-list')
      get "#{base}/rank_list?format=pdf&top=5", headers: auth_headers(admin)
      expect(response.media_type).to eq('application/pdf')
      expect(response.body[0, 4]).to eq('%PDF')
    end
  end
end
# rubocop:enable RSpec/MultipleMemoizedHelpers
