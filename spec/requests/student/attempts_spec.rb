# rubocop:disable Layout/LineLength, RSpec/ContextWording, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Student attempts', type: :request do
  let(:student) { create(:eng_student) }
  let(:headers) { auth_headers(student) }
  let(:exam_attrs) { {} }
  let(:exam) do
    build_engine_exam(parts: [{ name: 'Physics', duration_minutes: 30, questions: [{ type: 'single', key: ['B'] }, { type: 'multiple', key: %w[A C] }, { type: 'numerical', answer: 5 }] },
                              { name: 'Chemistry', duration_minutes: 30, questions: [{ type: 'single', key: ['D'] }] }], **exam_attrs)
  end
  let!(:attempt) do
    roster!(exam, student)
    start_attempt!(exam, student, at: at_time(14, 0))
  end
  let(:qs) { attempt.question_order.map { |id| ExamQuestion.find(id) } }
  let(:base) { "/api/v1/student/attempts/#{attempt.id}" }

  def at(hour, minute = 0, second = 0, &) = travel_to(at_time(hour, minute, second), &)

  describe 'GET /student/attempts/:id' do
    it 'returns the full payload with ordered questions, responses, palette and settings' do
      at(14, 10) { get base, headers: headers }
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data).to include(id: attempt.id, status: 'in_progress', remaining_seconds: 50 * 60, current_exam_question_id: qs.first.id,
                              questions_hidden: false)
      expect(data[:server_now]).to eq(at_time(14, 10).iso8601)
      expect(data[:exam]).to include(navigation: 'free', allow_back: true, early_submit: 'allowed', can_submit_now: true, part_wise_timing: false,
                                     warning_thresholds_seconds: [600, 300], heartbeat_interval_seconds: 10, calculator: 'none', scratchpad: true,
                                     fullscreen_required: true, timer_mode: 'continuous')
      expect(data[:parts].pluck(:name)).to eq(%w[Physics Chemistry])
      expect(data[:parts].first).to include(question_count: 3, status: 'open')
      expect(data[:palette][:overall]).to eq(not_visited: 3, not_answered: 1, answered: 0, marked: 0, answered_marked: 0)
      expect(data[:palette][:parts].first[:counts]).to include(not_answered: 1, not_visited: 2)
      expect(data[:questions].pluck(:number)).to eq([1, 2, 3, 4])
      expect(data[:student]).to include(name: student.name)
      expect(data[:violations]).to eq(count: 0, limit: nil, auto_submit: false)
      capture('attempt_show')
    end

    it 'never contains answer keys or solutions' do
      at(14, 10) { get base, headers: headers }
      %w[correct_options numeric_answer numeric_min numeric_max solution_text solution_image_url Because].each do |forbidden|
        expect(response.body).not_to include(forbidden)
      end
    end

    it 'supports a partial fetch by exam_question ids' do
      at(14, 10) { get "#{base}?question_ids=#{qs[1].id},#{qs[3].id}", headers: headers }
      expect(json[:data][:questions].pluck(:exam_question_id)).to eq([qs[1].id, qs[3].id])
    end

    it 'follows the shuffled option order for separately entered options' do
      attempt.update!(option_orders: { qs.first.id.to_s => %w[C A D B] })
      qs.first.question_version.update!(option_mode: 'separate')
      at(14, 10) { get base, headers: headers }
      options = json[:data][:questions].first[:options]
      expect(options.pluck(:label)).to eq(%w[C A D B])
      expect(options.pluck(:display_label)).to eq(%w[A B C D])
    end

    it 'hides the questions once submitted or while paused' do
      at(14, 10) { post "#{base}/submit", headers: headers }
      at(14, 11) { get base, headers: headers }
      expect(json[:data]).to include(status: 'submitted', questions: [], questions_hidden: true)
    end

    it 'cannot be read by another student, and not by staff' do
      other = create(:eng_student)
      at(14, 10) { get base, headers: auth_headers(other) }
      expect(response).to have_http_status(:not_found)
      at(14, 10) { get base, headers: auth_headers(create(:user, :admin)) }
      expect(response).to have_http_status(:forbidden)
    end

    it 'auto-submits lazily when the time is up' do
      at(15, 5) { get base, headers: headers }
      expect(json[:data]).to include(status: 'auto_submitted', submit_reason: 'timeout', remaining_seconds: 0)
      expect(attempt.reload.submitted_at).to eq(at_time(15, 0))
    end
  end

  describe 'PUT /student/attempts/:id/responses/:exam_question_id' do
    it 'saves an answer and returns the response, remaining time and server time' do
      at(14, 3) do
        put_response(attempt, qs[0].id, headers: headers, action: 'save', selected_options: ['B'], time_spent_seconds: 12, client_seq: 1)
      end
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(applied: true, remaining_seconds: 57 * 60, status: 'in_progress')
      expect(json[:data][:response]).to include(exam_question_id: qs[0].id, status: 'answered', selected_options: ['B'],
                                                time_spent_seconds: 12, client_seq: 1)
      capture('response_save', body: { action: 'save', selected_options: ['B'], time_spent_seconds: 12, client_seq: 1 })
    end

    it 'reads the action from the body even though Rails routes also use a param named action' do
      at(14, 3) { put_response(attempt, qs[1].id, headers: headers, action: 'mark', client_seq: 1) }
      expect(json[:data][:response][:status]).to eq('marked')
    end

    it 'ignores an out-of-order sequence number and returns the current state' do
      at(14, 3) { put_response(attempt, qs[0].id, headers: headers, action: 'save', selected_options: ['A'], client_seq: 5) }
      at(14, 4) { put_response(attempt, qs[0].id, headers: headers, action: 'save', selected_options: ['B'], client_seq: 4) }
      expect(json[:data]).to include(applied: false)
      expect(json[:data][:response]).to include(selected_options: ['A'], client_seq: 5)
    end

    it 'validates the answer shape with a 422' do
      at(14, 3) { put_response(attempt, qs[0].id, headers: headers, action: 'save', selected_options: %w[A B], client_seq: 1) }
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('exactly one')
      capture('response_invalid', body: { action: 'save', selected_options: %w[A B], client_seq: 1 })
    end

    it 'rejects answers for a question of another attempt' do
      other_exam = build_engine_exam
      at(14, 3) { put_response(attempt, other_exam.exam_questions.first.id, headers: headers, action: 'visit', client_seq: 1) }
      expect(response).to have_http_status(:not_found)
    end

    it 'does not let another student write to this attempt' do
      at(14, 3) { put_response(attempt, qs[0].id, headers: auth_headers(create(:eng_student)), action: 'visit', client_seq: 1) }
      expect(response).to have_http_status(:not_found)
    end

    it 'rejects writes once the attempt is finished' do
      at(14, 5) { post "#{base}/submit", headers: headers }
      at(14, 6) { put_response(attempt, qs[0].id, headers: headers, action: 'save', selected_options: ['A'], client_seq: 1) }
      expect(response).to have_http_status(:forbidden)
      expect(json[:code]).to eq('attempt_finished')
    end

    context 'with sequential navigation' do
      let(:exam_attrs) { { navigation: 'sequential', allow_back: false } }

      it 'rejects a jump with a navigation_not_allowed code' do
        at(14, 3) { put_response(attempt, qs[2].id, headers: headers, action: 'visit', client_seq: 1) }
        expect(response).to have_http_status(:forbidden)
        expect(json[:code]).to eq('navigation_not_allowed')
      end
    end

    context 'with part-wise timing' do
      let(:exam_attrs) { { part_wise_timing: true } }

      it 'rejects answers to a locked part and reports part clocks' do
        at(14, 10) { put_response(attempt, qs[3].id, headers: headers, action: 'visit', client_seq: 1) }
        expect(json[:code]).to eq('part_locked')
        at(14, 10) { get base, headers: headers }
        expect(json[:data][:parts].map { |p| [p[:status], p[:remaining_seconds]] }).to eq([['active', 20 * 60], ['locked', 30 * 60]])
      end
    end
  end

  describe 'PUT /student/attempts/:id/responses (batch)' do
    it 'flushes an offline queue in client_seq order and reports each item' do
      body = { items: [{ exam_question_id: qs[0].id, action: 'save', selected_options: ['C'], client_seq: 2 },
                       { exam_question_id: qs[0].id, action: 'save', selected_options: ['B'], client_seq: 1 },
                       { exam_question_id: qs[1].id, action: 'save', selected_options: ['Z'], client_seq: 3 }] }
      at(14, 8) { put "#{base}/responses", params: body, headers: headers, as: :json }
      expect(response).to have_http_status(:ok)
      results = json[:data][:results]
      expect(results.pluck(:client_seq)).to eq([1, 2, 3])
      expect(results[0..1]).to all(include(applied: true))
      expect(results[2]).to include(applied: false, error: include(code: 'invalid_answer'))
      expect(attempt.responses.find_by(exam_question_id: qs[0].id).selected_options).to eq(['C'])
      expect(json[:data]).to include(remaining_seconds: 52 * 60)
      capture('responses_batch', body: body)
    end

    it 'validates the items list' do
      at(14, 8) { put "#{base}/responses", params: { items: [] }, headers: headers, as: :json }
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe 'heartbeat, pause and resume' do
    context 'in pause mode' do
      let(:exam_attrs) { { timer_mode: 'pause', heartbeat_timeout_seconds: 30 } }

      it 'answers heartbeats with the remaining time' do
        at(14, 0, 20) { post "#{base}/heartbeat", headers: headers }
        expect(json[:data]).to include(status: 'in_progress', remaining_seconds: 3580)
        expect(attempt.reload.last_heartbeat_at).to eq(at_time(14, 0, 20))
        capture('attempt_heartbeat')
      end

      it 'pauses lazily after a lost heartbeat, then resumes with the timer restarted' do
        at(14, 10) { get base, headers: headers }
        expect(json[:data]).to include(status: 'paused', remaining_seconds: 3600, questions: [])
        expect(json[:data][:paused]).to include(is_paused: true, can_resume: true, pause_count: 1)

        at(14, 12) { post "#{base}/resume", headers: headers }
        expect(response).to have_http_status(:ok)
        expect(json[:data]).to include(status: 'in_progress', remaining_seconds: 3600)
        expect(json[:data][:resume]).to include(resumed: true, paused_seconds: 720, time_cut: false)
        expect(json[:data][:questions].size).to eq(4)
        capture('attempt_resume')
      end

      it 'accepts an explicit pause, also as a sendBeacon text/plain body carrying the token' do
        at(14, 0, 10) do
          _session, token = AuthSession.issue!(student)
          post "#{base}/pause", params: { token: token }.to_json, headers: { 'CONTENT_TYPE' => 'text/plain;charset=UTF-8' }
        end
        expect(response).to have_http_status(:ok)
        expect(json[:data]).to include(status: 'paused', pause_applied: true)
        expect(attempt.reload).to have_attributes(status: 'paused', paused_at: at_time(14, 0, 10))
        expect(attempt.events.pluck(:kind)).to include('pause')
      end

      it 'also accepts the token as a form-style body or query parameter' do
        at(14, 0, 10) do
          _session, token = AuthSession.issue!(student)
          post "#{base}/pause?token=#{token}", params: '', headers: { 'CONTENT_TYPE' => 'text/plain' }
        end
        expect(json[:data]).to include(status: 'paused')
      end

      it 'still needs a valid token for the beacon pause' do
        at(14, 0, 10) { post "#{base}/pause", params: 'nonsense', headers: { 'CONTENT_TYPE' => 'text/plain' } }
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'in continuous mode' do
      it 'ignores pause requests and lets resume simply return the attempt' do
        at(14, 5) { post "#{base}/pause", headers: headers }
        expect(json[:data]).to include(status: 'in_progress', pause_applied: false)
        at(14, 6) { post "#{base}/resume", headers: headers }
        expect(json[:data]).to include(status: 'in_progress', remaining_seconds: 54 * 60)
        expect(json[:data][:resume]).to include(resumed: false)
      end
    end
  end

  describe 'POST /student/attempts/:id/events' do
    let(:exam_attrs) { { tab_switch_limit: 2, auto_submit_on_violations: true } }

    it 'records the event and counts violations' do
      at(14, 5) { post "#{base}/events", params: { kind: 'tab_switch', data: { hidden_ms: 3000 } }, headers: headers, as: :json }
      expect(json[:data]).to include(recorded: true, counted: true, violation_count: 1, violation_limit: 2, auto_submitted: false)
      expect(attempt.events.find_by(kind: 'tab_switch').data).to eq('hidden_ms' => 3000)
      capture('attempt_event', body: { kind: 'tab_switch', data: { hidden_ms: 3000 } })
    end

    it 'does not count copy attempts as violations' do
      at(14, 5) { post "#{base}/events", params: { kind: 'copy_attempt' }, headers: headers, as: :json }
      expect(json[:data]).to include(recorded: true, counted: false, violation_count: 0)
    end

    it 'auto-submits when the limit is reached' do
      2.times { |i| at(14, 5 + i) { post "#{base}/events", params: { kind: 'fullscreen_exit' }, headers: headers, as: :json } }
      expect(json[:data]).to include(auto_submitted: true, status: 'auto_submitted', submit_reason: 'violations')
      expect(attempt.reload.status).to eq('auto_submitted')
    end

    it 'rejects unknown kinds' do
      at(14, 5) { post "#{base}/events", params: { kind: 'dance' }, headers: headers, as: :json }
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'only counts fullscreen exits when fullscreen is required' do
      exam.update!(fullscreen_required: false)
      at(14, 5) { post "#{base}/events", params: { kind: 'fullscreen_exit' }, headers: headers, as: :json }
      expect(json[:data]).to include(recorded: true, counted: false)
    end

    it 'ignores events after submission without error' do
      at(14, 5) { post "#{base}/submit", headers: headers }
      at(14, 6) { post "#{base}/events", params: { kind: 'tab_switch' }, headers: headers, as: :json }
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(recorded: false)
    end
  end

  describe 'POST /student/attempts/:id/submit' do
    it 'submits, stamps the time and is idempotent' do
      at(14, 20) { post "#{base}/submit", headers: headers }
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(status: 'submitted', submit_reason: 'student')
      capture('attempt_submit')
      at(14, 25) { post "#{base}/submit", headers: headers }
      expect(json[:data]).to include(status: 'submitted')
      expect(attempt.reload.submitted_at).to eq(at_time(14, 20))
      expect(attempt.events.where(kind: 'submit').count).to eq(1)
    end

    context 'when early submission is not allowed' do
      let(:exam_attrs) { { early_submit: 'not_allowed' } }

      it 'refuses until the time is up' do
        at(14, 20) { post "#{base}/submit", headers: headers }
        expect(response).to have_http_status(:forbidden)
        expect(json[:code]).to eq('early_submit_not_allowed')
        at(14, 20) { get base, headers: headers }
        expect(json[:data][:exam]).to include(can_submit_now: false)
        expect(attempt.reload.status).to eq('in_progress')
      end
    end

    context 'when early submission is allowed after X minutes' do
      let(:exam_attrs) { { early_submit: 'after_minutes', early_submit_after_minutes: 30 } }

      it 'allows it only after the minutes have passed' do
        at(14, 29) { post "#{base}/submit", headers: headers }
        expect(response).to have_http_status(:forbidden)
        expect(json[:errors].first).to include('after 30 minutes')
        at(14, 31) { post "#{base}/submit", headers: headers }
        expect(response).to have_http_status(:ok)
        expect(json[:data][:status]).to eq('submitted')
      end
    end
  end
end
# rubocop:enable Layout/LineLength, RSpec/ContextWording, RSpec/MultipleMemoizedHelpers
