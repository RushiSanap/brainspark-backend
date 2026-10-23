# rubocop:disable RSpec/MultipleMemoizedHelpers, Rails/SkipsModelValidations
require 'rails_helper'

RSpec.describe 'Live monitoring API', type: :request do
  let(:now) { Time.current.change(usec: 0) }
  let!(:world) { AnalyticsWorld.tiny(absent: 1, in_progress: 1, now: now) }
  let(:exam) { world.exam }
  let(:admin_headers) { auth_headers(world.admin) }
  let(:teacher_headers) { auth_headers(world.teacher) }
  let(:running) { world.in_progress_student }
  let(:running_attempt) { Attempt.find_by!(student: running) }
  let(:absent) { world.absent_students.first }

  before do
    exam.update_columns(window_start_at: now - 10.minutes, window_end_at: now + 50.minutes, hard_login_at: now + 20.minutes,
                        hard_end_at: now + 110.minutes)
    running_attempt.update_columns(last_heartbeat_at: now - 3.seconds, effective_end_at: now + 50.minutes)
  end

  def url(suffix, student: running) = "/api/v1/exams/#{exam.id}/students/#{student.id}/#{suffix}"

  describe 'GET /exams/:id/monitor' do
    it 'lists every rostered student with totals' do
      get "/api/v1/exams/#{exam.id}/monitor", headers: admin_headers
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data[:totals]).to eq(not_started: 1, in_progress: 1, paused: 0, disconnected: 0, submitted: 9, auto_submitted: 1, total: 12)
      expect(data[:students].size).to eq(12)
      expect(data[:exam]).to include(id: exam.id, total_questions: 5, heartbeat_timeout_seconds: 30, phase: 'open')
      live = data[:students].find { |r| r[:student][:id] == running.id }
      expect(live).to include(state: 'in_progress', attempt_number: 1, total_questions: 5)
      expect(live[:remaining_seconds]).to be_within(3).of(3000)
      expect(data[:server_time]).to match(/\A\d{4}-\d\d-\d\dT/)
    end

    it 'filters by state and by batch' do
      get "/api/v1/exams/#{exam.id}/monitor?state=in_progress", headers: admin_headers
      expect(json[:data][:students].size).to eq(1)
      get "/api/v1/exams/#{exam.id}/monitor?batch_id=#{world.batch(:c).id}", headers: admin_headers
      expect(json[:data][:students].size).to eq(3)
      get "/api/v1/exams/#{exam.id}/monitor?state=bogus", headers: admin_headers
      expect(response).to have_http_status(422)
    end

    it 'shows a teacher only their batches and refuses other people' do
      get "/api/v1/exams/#{exam.id}/monitor", headers: teacher_headers
      expect(json[:data][:students].size).to eq(6) # Batch A: S1-S4, the absent and the running student
      get "/api/v1/exams/#{exam.id}/monitor", headers: auth_headers(world.other_teacher)
      expect(response).to have_http_status(:forbidden)
      get "/api/v1/exams/#{exam.id}/monitor", headers: auth_headers(world.student(1))
      expect(response).to have_http_status(:forbidden)
      get "/api/v1/exams/#{exam.id}/monitor"
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST grant_time' do
    let(:clock) { instance_double(Attempts::Clock, remaining_seconds: 3000) }

    before do
      allow(Attempts::Clock).to receive(:new).and_return(clock)
      allow(clock).to receive(:grant_time!) do |minutes:, **|
        running_attempt.update!(extra_seconds: running_attempt.extra_seconds + (minutes * 60),
                                effective_end_at: running_attempt.effective_end_at + (minutes * 60))
        running_attempt
      end
    end

    it 'extends a running attempt through Attempts::Clock and logs it' do
      post url('grant_time'), params: { minutes: 15, allow_past_hard_end: true }, headers: admin_headers
      expect(response).to have_http_status(:ok)
      expect(clock).to have_received(:grant_time!).with(minutes: 15, allow_past_hard_end: true)
      expect(json[:data]).to include(mode: 'attempt', minutes: 15, applied_seconds: 900, capped: false)
      expect(json[:data][:student]).to include(state: 'in_progress', extra_seconds: 900)
      event = running_attempt.events.find_by!(kind: 'time_granted')
      expect(event.data).to include('requested_seconds' => 900, 'applied_seconds' => 900)
      audit = AuditLog.find_by!(action: 'monitoring.grant_time')
      expect(audit).to have_attributes(actor_id: world.admin.id)
      expect(audit.changeset).to include('minutes' => 15, 'mode' => 'attempt')
    end

    it 'does not add a second event when the clock already logged one' do
      allow(clock).to receive(:grant_time!) do |minutes:, **|
        running_attempt.update!(extra_seconds: minutes * 60)
        running_attempt.events.create!(kind: 'time_granted', data: { applied_seconds: minutes * 60 })
      end
      post url('grant_time'), params: { minutes: 5 }, headers: admin_headers
      expect(running_attempt.events.where(kind: 'time_granted').count).to eq(1)
    end

    it 'reports capping' do
      allow(clock).to receive(:grant_time!) { |minutes:, **| running_attempt.update!(extra_seconds: 60) && minutes }
      post url('grant_time'), params: { minutes: 10 }, headers: admin_headers
      expect(json[:data]).to include(applied_seconds: 60, capped: true)
    end

    it 'stores compensatory minutes when the student has not started' do
      post url('grant_time', student: absent), params: { minutes: 20, allow_past_hard_end: true }, headers: admin_headers
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(mode: 'roster', minutes: 20)
      roster = ExamStudent.find_by!(exam: exam, student: absent)
      expect(roster).to have_attributes(compensatory_minutes: 20, allow_past_hard_end: true)
      post url('grant_time', student: absent), params: { minutes: 10 }, headers: admin_headers
      expect(roster.reload).to have_attributes(compensatory_minutes: 30, allow_past_hard_end: true)
      expect(clock).not_to have_received(:grant_time!)
    end

    it 'refuses a submitted student, bad minutes and strangers' do
      post url('grant_time', student: world.student(1)), params: { minutes: 5 }, headers: admin_headers
      expect(response).to have_http_status(:conflict)
      post url('grant_time'), params: { minutes: 0 }, headers: admin_headers
      expect(response).to have_http_status(422)
      post url('grant_time'), params: { minutes: 'ten' }, headers: admin_headers
      expect(response).to have_http_status(422)
      post url('grant_time'), headers: admin_headers
      expect(response).to have_http_status(422)
      post url('grant_time', student: create(:an_student, batch: world.batch(:a))), params: { minutes: 5 }, headers: admin_headers
      expect(response).to have_http_status(:not_found)
    end

    it 'enforces the permission matrix' do
      post url('grant_time'), params: { minutes: 5 }, headers: teacher_headers
      expect(response).to have_http_status(:ok) # batch A, own exam
      post url('grant_time', student: world.student(5)), params: { minutes: 5 }, headers: teacher_headers
      expect(response).to have_http_status(:forbidden) # batch B
      post url('grant_time'), params: { minutes: 5 }, headers: auth_headers(world.other_teacher)
      expect(response).to have_http_status(:forbidden)
      post url('grant_time'), params: { minutes: 5 }, headers: auth_headers(running)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'grant_time with the real clock' do
    it 'adds the minutes to the attempt end' do
      before_end = running_attempt.effective_end_at
      post url('grant_time'), params: { minutes: 10 }, headers: admin_headers
      expect(response).to have_http_status(:ok)
      expect(running_attempt.reload.effective_end_at).to be_within(1).of(before_end + 10.minutes)
      expect(running_attempt.extra_seconds).to eq(600)
      expect(json[:data][:student][:remaining_seconds]).to be_within(3).of(3600)
    end
  end

  describe 'POST force_submit' do
    before do
      allow(Attempts::Finalizer).to receive(:call) do |attempt:, reason:|
        attempt.update!(status: 'auto_submitted', submitted_at: Time.current, submit_reason: reason)
        attempt
      end
    end

    it 'submits the open attempt with reason forced and logs the event' do
      post url('force_submit'), headers: admin_headers
      expect(response).to have_http_status(:ok)
      expect(Attempts::Finalizer).to have_received(:call).with(attempt: running_attempt, reason: 'forced').once
      expect(json[:data]).to include(attempt_id: running_attempt.id, status: 'auto_submitted')
      expect(json[:data][:student][:state]).to eq('auto_submitted')
      expect(running_attempt.events.where(kind: 'force_submit').count).to eq(1)
      expect(AuditLog.where(action: 'monitoring.force_submit', actor_id: world.admin.id).count).to eq(1)
    end

    it 'refuses when there is no open attempt' do
      post url('force_submit', student: world.student(1)), headers: admin_headers
      expect(response).to have_http_status(:conflict)
      post url('force_submit', student: absent), headers: admin_headers
      expect(response).to have_http_status(:conflict)
      expect(Attempts::Finalizer).not_to have_received(:call)
    end

    it 'is limited to staff who own the exam and the student' do
      post url('force_submit'), headers: auth_headers(world.other_teacher)
      expect(response).to have_http_status(:forbidden)
      post url('force_submit'), headers: auth_headers(world.student(2))
      expect(response).to have_http_status(:forbidden)
      expect(Attempts::Finalizer).not_to have_received(:call)
    end
  end

  describe 'force_submit with the real finalizer' do
    it 'finalizes the attempt, logs the event and evaluates it' do
      create(:an_response, attempt: running_attempt, exam_question: world.eq(1), selected_options: ['A'])
      post url('force_submit'), headers: admin_headers
      expect(response).to have_http_status(:ok)
      expect(running_attempt.reload).to have_attributes(status: 'auto_submitted', submit_reason: 'forced')
      expect(running_attempt.events.where(kind: 'force_submit').count).to eq(1)
      expect(Result.find_by(attempt: running_attempt)).to be_present
      expect(json[:data][:student][:state]).to eq('auto_submitted')
    end
  end

  describe 'POST allow_reentry' do
    let!(:sessions) { Array.new(2) { AuthSession.issue!(running).first } }

    it 'revokes the student sessions, detaches the attempt and resumes a stuck pause' do
      running_attempt.update!(status: 'paused', paused_at: now - 2.minutes, pause_count: 1, auth_session_id: sessions.first.id)
      post url('allow_reentry'), headers: admin_headers
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(revoked_sessions: 2, resumed: true)
      expect(AuthSession.active.where(user_id: running.id)).to be_empty
      expect(sessions.map { |s| s.reload.revoked_reason }).to eq(%w[admin_reentry admin_reentry])
      expect(running_attempt.reload).to have_attributes(status: 'in_progress', paused_at: nil, auth_session_id: nil)
      expect(running_attempt.events.pluck(:kind)).to include('resume', 'session_replaced')
      expect(json[:data][:student][:state]).to eq('in_progress')
      expect(AuditLog.find_by!(action: 'monitoring.allow_reentry').changeset).to include('revoked_sessions' => 2, 'resumed' => true)
    end

    it 'works for a running attempt too and keeps other students logged in' do
      other = AuthSession.issue!(world.student(1)).first
      post url('allow_reentry'), headers: admin_headers
      expect(json[:data]).to include(revoked_sessions: 2, resumed: false)
      expect(other.reload.revoked_at).to be_nil
    end

    it 'needs an open attempt' do
      post url('allow_reentry', student: world.student(1)), headers: admin_headers
      expect(response).to have_http_status(:conflict)
    end
  end

  describe 'POST retest' do
    let(:window) do
      { window_start_at: (now - 5.minutes).iso8601, hard_login_at: (now + 30.minutes).iso8601, hard_end_at: (now + 3.hours).iso8601 }
    end
    let(:student) { world.student(8) }

    it 'stores the new window and opens the next attempt number' do
      post url('retest', student: student), params: window, headers: admin_headers
      expect(response).to have_http_status(:ok)
      roster = ExamStudent.find_by!(exam: exam, student: student)
      expect(roster).to have_attributes(retest_attempt_number: 2, window_start_override_at: be_within(1).of(now - 5.minutes),
                                        hard_login_override_at: be_within(1).of(now + 30.minutes),
                                        hard_end_override_at: be_within(1).of(now + 3.hours))
      expect(roster.retest_allowed_from).to be_within(5).of(Time.current)
      expect(json[:data]).to include(mode: 'retest', attempt_number: 2)
      expect(json[:data][:student]).to include(state: 'submitted', retest_pending: true)
      expect(Notification.where(user: student, kind: 'exam_retest').count).to eq(1)
      expect(AuditLog.find_by!(action: 'monitoring.retest').changeset).to include('retest_attempt_number' => 2, 'mode' => 'retest')
    end

    it 'is picked up by the student engine (Attempts::Eligibility)' do
      post url('retest', student: student), params: window, headers: admin_headers
      roster = ExamStudent.find_by!(exam: exam, student: student)
      eligibility = Attempts::Eligibility.new(exam: exam.reload, exam_student: roster, latest_attempt: world.attempt_of(8),
                                              now: Time.current)
      expect(eligibility.retest_pending?).to be(true)
      expect(eligibility.next_attempt_number).to eq(2)
      expect(eligibility.block).to be_nil
    end

    it 'gives a student who never started a fresh window without a retest number' do
      post url('retest', student: absent), params: window, headers: admin_headers
      expect(json[:data]).to include(mode: 'new_window', attempt_number: nil)
      expect(ExamStudent.find_by!(exam: exam, student: absent)).to have_attributes(retest_attempt_number: nil)
      expect(ExamStudent.find_by!(exam: exam, student: absent).window_start_override_at).to be_present
    end

    it 'refuses while an attempt is open, and invalid windows' do
      post url('retest'), params: window, headers: admin_headers
      expect(response).to have_http_status(:conflict)
      post url('retest', student: student), params: window.merge(hard_login_at: (now - 10.minutes).iso8601), headers: admin_headers
      expect(response).to have_http_status(422)
      expect(json[:errors].join).to include('hard_login_at must be after window_start_at')
      post url('retest', student: student), params: window.merge(hard_end_at: (now + 20.minutes).iso8601), headers: admin_headers
      expect(response).to have_http_status(422)
      post url('retest', student: student), params: window.except(:hard_end_at), headers: admin_headers
      expect(response).to have_http_status(422)
      post url('retest', student: student), params: window.merge(window_start_at: 'soon'), headers: admin_headers
      expect(response).to have_http_status(422)
      expect(ExamStudent.find_by!(exam: exam, student: student).retest_attempt_number).to be_nil
    end

    it 'respects teacher scope' do
      post url('retest', student: world.student(1)), params: window, headers: teacher_headers
      expect(response).to have_http_status(:ok)
      post url('retest', student: student), params: window, headers: teacher_headers
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST /exams/:id/messages' do
    it 'notifies the chosen students in-app without email' do
      ids = [world.student(1).id, running.id, create(:an_student).id]
      body = { student_ids: ids, title: 'Network issue', body: 'Please refresh if the page freezes.' }
      post "/api/v1/exams/#{exam.id}/messages", params: body, headers: admin_headers
      expect(response).to have_http_status(:created)
      expect(json[:data]).to eq(sent: 2)
      notes = Notification.where(kind: 'exam_message')
      expect(notes.pluck(:user_id)).to contain_exactly(world.student(1).id, running.id)
      expect(notes.first).to have_attributes(title: 'Network issue', body: 'Please refresh if the page freezes.', emailed_at: nil)
      expect(notes.first.data).to include('exam_id' => exam.id)
      expect(AuditLog.where(action: 'monitoring.message').count).to eq(1)
    end

    it 'messages the whole roster, or a teacher batches only' do
      post "/api/v1/exams/#{exam.id}/messages", params: { title: 'All', body: 'Hello everyone' }, headers: admin_headers
      expect(json[:data][:sent]).to eq(12)
      post "/api/v1/exams/#{exam.id}/messages", params: { title: 'Mine', body: 'Hello batch A' }, headers: teacher_headers
      expect(json[:data][:sent]).to eq(6)
      post "/api/v1/exams/#{exam.id}/messages", params: { student_ids: [world.student(5).id], title: 'Nope', body: 'x' },
                                                headers: teacher_headers
      expect(json[:data][:sent]).to eq(0)
    end

    it 'validates and enforces permissions' do
      post "/api/v1/exams/#{exam.id}/messages", params: { body: 'no title' }, headers: admin_headers
      expect(response).to have_http_status(422)
      post "/api/v1/exams/#{exam.id}/messages", params: { title: ' ', body: 'x' }, headers: admin_headers
      expect(response).to have_http_status(422)
      post "/api/v1/exams/#{exam.id}/messages", params: { title: 't', body: 'x' }, headers: auth_headers(world.student(1))
      expect(response).to have_http_status(:forbidden)
      post "/api/v1/exams/#{exam.id}/messages", params: { title: 't', body: 'x' }, headers: auth_headers(world.other_teacher)
      expect(response).to have_http_status(:forbidden)
    end
  end
end
# rubocop:enable RSpec/MultipleMemoizedHelpers, Rails/SkipsModelValidations
