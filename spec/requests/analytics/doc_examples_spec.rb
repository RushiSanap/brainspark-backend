# rubocop:disable RSpec/MultipleMemoizedHelpers, Rails/SkipsModelValidations
require 'rails_helper'

# One request per example, tagged `doc:`. Run with DOC_EXAMPLES=1 to write the real responses to tmp/api_examples/*.json;
# docs/api/analytics.md copies its examples from those files. Also a smoke test of every endpoint.
RSpec.describe 'Analytics API doc examples', type: :request do
  let(:now) { Time.current.change(usec: 0) }
  let!(:world) { AnalyticsWorld.tiny(absent: 2, in_progress: 1, now: now) }
  let(:exam) { world.exam }
  let(:admin_headers) { auth_headers(world.admin) }
  let(:base) { "/api/v1/exams/#{exam.id}" }

  describe 'exam analytics' do
    it 'summary', doc: 'analytics_summary' do
      get "#{base}/analytics/summary?group_by=batch", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'absent list', doc: 'analytics_summary_list' do
      get "#{base}/analytics/summary?list=absent", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'chapter breakdown', doc: 'analytics_breakdown_chapter' do
      get "#{base}/analytics/breakdown?level=chapter", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'question breakdown', doc: 'analytics_breakdown_question' do
      get "#{base}/analytics/breakdown?level=question&batch_type=regular", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'question students', doc: 'analytics_question_students' do
      get "#{base}/analytics/questions/#{world.eq(3).id}/students?outcome=wrong&per_page=3", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'rank list', doc: 'analytics_rank_list' do
      get "#{base}/analytics/rank_list?per_page=3", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'top list', doc: 'analytics_rank_list_top' do
      get "#{base}/analytics/rank_list?top=2&batch_id=#{world.batch(:b).id}", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'forbidden', doc: 'analytics_forbidden' do
      get "#{base}/analytics/summary", headers: auth_headers(world.other_teacher)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'batch, student and attendance reports' do
    before do
      world.add_exam(title: 'Chapter Test 3', creator: world.admin, days_ago: 5, roster: [1, 2, 3, 4, 5],
                     outcomes: { 1 => %w[C C], 2 => %w[C W], 5 => %w[W W] })
    end

    it 'batch dashboard', doc: 'analytics_batch' do
      get "/api/v1/analytics/batches/#{world.batch(:a).id}?exams=5", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'heat map', doc: 'analytics_heatmap' do
      get '/api/v1/analytics/heatmap', params: { batch_ids: [world.batch(:a).id, world.batch(:b).id], exams: 5 }, headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'student report', doc: 'analytics_student' do
      get "/api/v1/analytics/students/#{world.student(5).id}", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'attendance', doc: 'analytics_attendance' do
      get "/api/v1/analytics/attendance?batch_id=#{world.batch(:a).id}&per_page=3", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'live monitoring' do
    let(:running) { world.in_progress_student }
    let(:running_attempt) { Attempt.find_by!(student: running) }

    before do
      exam.update_columns(window_start_at: now - 10.minutes, window_end_at: now + 50.minutes, hard_login_at: now + 20.minutes,
                          hard_end_at: now + 110.minutes)
      running_attempt.update_columns(last_heartbeat_at: now - 3.seconds, effective_end_at: now + 50.minutes, violation_count: 1)
      create(:an_response, attempt: running_attempt, exam_question: world.eq(1), selected_options: ['A'])
      create(:an_response, attempt: running_attempt, exam_question: world.eq(2), selected_options: ['B'])
      running_attempt.update_columns(current_exam_question_id: world.eq(4).id)
      stuck = create(:an_student, name: 'Dropped Dee', batch: world.batch(:b))
      create(:an_exam_student, exam: exam, student: stuck)
      create(:an_attempt, exam: exam, student: stuck, status: 'in_progress', submitted_at: nil, started_at: now - 9.minutes,
                          effective_end_at: now + 51.minutes, last_heartbeat_at: now - 3.minutes, ip_address: '10.1.1.9')
    end

    it 'board', doc: 'monitor' do
      get "#{base}/monitor?state=in_progress", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'board totals', doc: 'monitor_totals' do
      get "#{base}/monitor?state=disconnected", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'grant time', doc: 'monitor_grant_time' do
      post "#{base}/students/#{running.id}/grant_time", params: { minutes: 10 }, headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'grant time before the exam started', doc: 'monitor_grant_time_roster' do
      post "#{base}/students/#{world.absent_students.first.id}/grant_time", params: { minutes: 15, allow_past_hard_end: true },
                                                                            headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'force submit', doc: 'monitor_force_submit' do
      post "#{base}/students/#{running.id}/force_submit", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'allow re-entry', doc: 'monitor_allow_reentry' do
      AuthSession.issue!(running)
      post "#{base}/students/#{running.id}/allow_reentry", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'retest', doc: 'monitor_retest' do
      start = now + 1.day
      window = { window_start_at: start.iso8601, hard_login_at: (start + 30.minutes).iso8601, hard_end_at: (start + 2.hours).iso8601 }
      post "#{base}/students/#{world.student(8).id}/retest", params: window, headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'message', doc: 'monitor_message' do
      post "#{base}/messages", params: { student_ids: [running.id], title: 'Network issue', body: 'Refresh the page if it freezes.' },
                               headers: admin_headers
      expect(response).to have_http_status(:created)
    end
  end

  describe 'objections' do
    let(:q3) { world.eq(3) }

    before do
      exam.update!(negative_marking: true, numerical_negative: true, allow_objections: true)
      create(:an_objection, exam_question: q3, student: world.student(3), reason: 'Option A is also correct (see NCERT p. 112).')
      create(:an_objection, exam_question: q3, student: world.student(4), reason: 'The stem is ambiguous.')
    end

    it 'list', doc: 'objections_index' do
      get "#{base}/objections", headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'resolve', doc: 'objection_resolve' do
      objection = Objection.find_by!(student: world.student(3))
      body = { resolution: 'accept_multiple', correct_options: ['A'], note: 'Both accepted.' }
      post "/api/v1/objections/#{objection.id}/resolve", params: body, headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'direct key fix', doc: 'exam_question_key' do
      body = { resolution: 'drop', dropped_mode: 'full_marks', note: 'Printing error.' }
      post "#{base}/questions/#{world.eq(1).id}/key", params: body, headers: admin_headers
      expect(response).to have_http_status(:ok)
    end

    it 'validation error', doc: 'objection_resolve_error' do
      objection = Objection.find_by!(student: world.student(3))
      body = { resolution: 'change_key', correct_options: ['Z'] }
      post "/api/v1/objections/#{objection.id}/resolve", params: body, headers: admin_headers
      expect(response).to have_http_status(422)
    end
  end
end
# rubocop:enable RSpec/MultipleMemoizedHelpers, Rails/SkipsModelValidations
