# rubocop:disable Layout/LineLength
require 'rails_helper'

RSpec.describe 'Student exams', type: :request do
  let(:student) { create(:eng_student) }
  let(:headers) { auth_headers(student) }
  let(:exam) do
    build_engine_exam(title: 'NEET Mock 12', instructions: 'Read carefully.', negative_marking: true, negative_marks: 1, calculator: 'basic',
                      parts: [{ name: 'Physics', questions: Array.new(3) do
                        { type: 'single', negative: 1 }
                      end, subject: create(:subject, name: 'Physics') },
                              { name: 'Chemistry', questions: Array.new(2) do
                                { type: 'single', negative: 1 }
                              end, subject: create(:subject, name: 'Chemistry') }])
  end

  before { roster!(exam, student) }

  describe 'GET /student/exams' do
    it 'groups the roster exams and never exposes content' do
      upcoming = build_engine_exam(title: 'Later', window_start_at: at_time(18, 0), window_end_at: at_time(19, 0), hard_login_at: at_time(18, 30),
                                   hard_end_at: at_time(19, 15))
      roster!(upcoming, student)
      travel_to(at_time(13, 0)) do
        get '/api/v1/student/exams', headers: headers
      end
      expect(response).to have_http_status(:ok)
      expect(json[:data][:upcoming].pluck(:title)).to eq(['NEET Mock 12', 'Later'])
      expect(json[:data][:live]).to eq([])
      expect(response.body).not_to include('correct_options')
      expect(response.body).not_to include('question_text')
    end

    it 'shows an open exam as live with start details and countdown to login close' do
      travel_to(at_time(14, 10)) { get '/api/v1/student/exams', headers: headers }
      live = json[:data][:live].first
      expect(live).to include(title: 'NEET Mock 12', can_start: true, can_resume: false, attempt_status: 'not_started', phase: 'open',
                              duration_minutes: 60, seconds_until_start: 0, subjects: %w[Physics Chemistry])
      expect(live[:can_start_reason]).to be_nil
      expect(live[:server_now]).to be_present
      capture('exams_index')
    end

    it 'blocks start before the window with a reason and a countdown' do
      travel_to(at_time(13, 30)) { get '/api/v1/student/exams', headers: headers }
      item = json[:data][:upcoming].first
      expect(item).to include(can_start: false, seconds_until_start: 1800)
      expect(item[:can_start_reason]).to include(code: 'not_started_yet')
    end

    it 'shows a resumable attempt as live and a finished one as completed, awaiting results' do
      attempt = start_attempt!(exam, student, at: at_time(14, 5))
      travel_to(at_time(14, 10)) { get '/api/v1/student/exams', headers: headers }
      expect(json[:data][:live].first).to include(can_resume: true, can_start: false, attempt_status: 'in_progress', attempt_id: attempt.id)

      travel_to(at_time(14, 20)) { Attempts::Finalizer.call(attempt: attempt, reason: 'student') }
      travel_to(at_time(14, 21)) { get '/api/v1/student/exams', headers: headers }
      done = json[:data][:completed].first
      expect(done).to include(attempt_status: 'submitted', result_status: 'awaiting', can_start: false, result: nil)
      expect(json[:data][:live]).to eq([])
    end

    it 'marks exams whose login closed without an attempt as absent in completed' do
      travel_to(at_time(14, 40)) { get '/api/v1/student/exams', headers: headers }
      expect(json[:data][:completed].first).to include(attempt_status: 'absent', can_start: false, result_status: nil)
    end

    it 'includes the score and rank once results are published, following the visibility setting' do
      attempt = submit_with!(exam, student, { exam.exam_questions.first => ['A'] })
      exam.update!(results_published_at: at_time(16, 0))
      travel_to(at_time(17, 0)) { get '/api/v1/student/exams', headers: headers }
      expect(json[:data][:completed].first).to include(result_status: 'published', result: include(score: 4.0, rank: 1))
      exam.update!(result_visibility: 'own')
      travel_to(at_time(17, 0)) { get '/api/v1/student/exams', headers: headers }
      expect(json[:data][:completed].first[:result]).to eq(score: 4.0, max_score: 20.0)
      expect(attempt.result).to be_present
    end

    it 'always lists the demo exam as live, even without a roster entry' do
      build_engine_exam(title: 'Demo', is_demo: true, window_start_at: nil, window_end_at: nil, hard_login_at: nil, hard_end_at: nil)
      stranger = create(:eng_student)
      get '/api/v1/student/exams', headers: auth_headers(stranger)
      expect(json[:data][:live].pluck(:title)).to eq(['Demo'])
      expect(json[:data][:live].first).to include(is_demo: true, can_start: true)
    end

    it 'does not list exams of other students or draft exams' do
      other = create(:eng_student)
      roster!(build_engine_exam(title: 'Not mine'), other)
      draft = build_engine_exam(title: 'Draft', status: 'draft')
      roster!(draft, student)
      travel_to(at_time(14, 10)) { get '/api/v1/student/exams', headers: headers }
      titles = json[:data].values_at(:live, :upcoming, :completed).flatten.pluck(:title)
      expect(titles).to eq(['NEET Mock 12'])
    end

    it 'is for students only' do
      get '/api/v1/student/exams', headers: auth_headers(create(:user, :admin))
      expect(response).to have_http_status(:forbidden)
      get '/api/v1/student/exams'
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /student/exams/:id' do
    it 'returns instructions data and the actual schedule' do
      travel_to(at_time(14, 0)) { get "/api/v1/student/exams/#{exam.id}", headers: headers }
      data = json[:data]
      expect(response).to have_http_status(:ok)
      expect(data).to include(instructions: 'Read carefully.', calculator: 'basic', scratchpad: true, practice_only: false)
      expect(data[:marking_scheme]).to include(negative_marking: true, negative_marks: 1.0, multiple_scheme: 'all_or_nothing')
      expect(data[:palette_legend].pluck(:status)).to eq(%w[not_visited not_answered answered marked answered_marked])
      expect(data[:navigation]).to include(navigation: 'free', allow_back: true, early_submit: 'allowed')
      expect(data[:parts].pluck(:name)).to eq(%w[Physics Chemistry])
      expect(data[:proctoring]).to include(fullscreen_required: true)
      expect(data[:my_schedule]).to include(shortened: false, shortened_minutes: 0, actual_minutes: 60.0)
      expect(data[:my_schedule][:ends_at]).to eq(at_time(15, 0).iso8601)
      capture('exam_instructions')
    end

    it 'flags a shortened exam for a late starter' do
      travel_to(at_time(14, 20)) { get "/api/v1/student/exams/#{exam.id}", headers: headers }
      schedule = json[:data][:my_schedule]
      expect(schedule).to include(shortened: true, shortened_minutes: 5, actual_minutes: 55.0)
      expect(schedule[:ends_at]).to eq(at_time(15, 15).iso8601)
    end

    it 'includes extra time for flagged students' do
      slow = create(:eng_student, extra_time_percent: 10)
      roster!(exam, slow)
      travel_to(at_time(14, 0)) { get "/api/v1/student/exams/#{exam.id}", headers: auth_headers(slow) }
      expect(json[:data][:my_schedule]).to include(extra_minutes: 6.0, actual_minutes: 66.0)
    end

    it 'is not found for exams the student is not assigned to' do
      other = create(:eng_student)
      get "/api/v1/student/exams/#{exam.id}", headers: auth_headers(other)
      expect(response).to have_http_status(:not_found)
    end

    it 'says practice only for the demo exam' do
      demo = build_engine_exam(is_demo: true, window_start_at: nil, window_end_at: nil, hard_login_at: nil, hard_end_at: nil)
      get "/api/v1/student/exams/#{demo.id}", headers: auth_headers(create(:eng_student))
      expect(json[:data]).to include(practice_only: true)
    end
  end

  describe 'POST /student/exams/:id/start' do
    it 'creates the attempt and returns the full payload without answer keys' do
      travel_to(at_time(14, 10)) do
        post "/api/v1/student/exams/#{exam.id}/start", params: { accepted_instructions: true }, headers: headers, as: :json
      end
      expect(response).to have_http_status(:created)
      data = json[:data]
      expect(data).to include(status: 'in_progress', remaining_seconds: 3600, resumed: false)
      expect(data[:effective_end_at]).to eq(at_time(15, 10).iso8601)
      expect(data[:questions].size).to eq(5)
      expect(data[:questions].first).to include(number: 1, part_id: exam.parts.first.id, answer_type: 'single')
      expect(data[:questions].first[:response]).to include(status: 'not_answered', selected_options: [])
      expect(response.body).not_to include('correct_options')
      expect(response.body).not_to include('solution_text')
      expect(response.body).not_to include('numeric_answer')
      capture('exam_start', body: { accepted_instructions: true })
    end

    it 'requires accepted_instructions' do
      travel_to(at_time(14, 10)) { post "/api/v1/student/exams/#{exam.id}/start", params: {}, headers: headers, as: :json }
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'returns the same attempt when called again (resume path)' do
      travel_to(at_time(14, 10)) do
        post "/api/v1/student/exams/#{exam.id}/start", params: { accepted_instructions: true }, headers: headers, as: :json
        first = json[:data][:id]
        post "/api/v1/student/exams/#{exam.id}/start", params: { accepted_instructions: true }, headers: headers, as: :json
        expect(response).to have_http_status(:ok)
        expect(json[:data]).to include(id: first, resumed: true)
      end
    end

    it 'returns exam rule errors with codes' do
      travel_to(at_time(14, 35)) do
        post "/api/v1/student/exams/#{exam.id}/start", params: { accepted_instructions: true }, headers: headers, as: :json
      end
      expect(response).to have_http_status(:forbidden)
      expect(json).to include(code: 'login_closed')
      capture('exam_start_error', body: { accepted_instructions: true })
    end

    it 'refuses students that are not on the roster' do
      travel_to(at_time(14, 10)) do
        post "/api/v1/student/exams/#{exam.id}/start", params: { accepted_instructions: true },
                                                       headers: auth_headers(create(:eng_student)), as: :json
      end
      expect(json).to include(code: 'not_on_roster')
    end
  end
end
# rubocop:enable Layout/LineLength
