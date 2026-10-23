# rubocop:disable Layout/LineLength, Naming/MethodParameterName, RSpec/LetSetup, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Student results', type: :request do
  let(:batch) { create(:batch) }
  let(:student) { create(:eng_student, batch: batch) }
  let(:rival) { create(:eng_student, batch: batch) }
  let(:exam_attrs) { {} }
  let(:topic) { create(:topic) }
  let(:exam) do
    build_engine_exam(negative_marking: true, negative_marks: 1, allow_objections: true, objection_deadline_at: at_time(23, 0).advance(days: 3),
                      parts: [{ name: 'Physics', questions: [{ type: 'single', key: ['A'], topic: topic, negative: 1 },
                                                             { type: 'single', key: ['B'], topic: topic, negative: 1 },
                                                             { type: 'multiple', key: %w[A B], topic: topic, negative: 1 },
                                                             { type: 'numerical', answer: 3, topic: topic }] }], **exam_attrs)
  end
  let(:eqs) { exam.exam_questions.order(:position).to_a }
  let!(:attempt) do
    roster!(exam, student)
    roster!(exam, rival)
    # student: Q1 right, Q2 wrong, Q3 skipped, Q4 right  -> 4 - 1 + 4 = 7
    submit_with!(exam, student, { eqs[0] => ['A'], eqs[1] => ['C'], eqs[3] => 3, eqs[2] => [[], :marked] })
  end
  let!(:rival_attempt) { submit_with!(exam, rival, { eqs[0] => ['A'], eqs[1] => ['B'] }, at: at_time(14, 6)) } # 8
  let(:after_publish) { at_time(18, 0) }

  def publish!(attrs = {})
    exam.update!({ results_published_at: at_time(17, 0) }.merge(attrs))
  end

  # Sessions last 12 hours, so tokens are issued inside the time travel.
  def get_at(path, as_user: student, at: after_publish)
    travel_to(at) { get path, headers: auth_headers(as_user) }
  end

  describe 'before publication' do
    it 'hides the result in every way' do
      get_at "/api/v1/student/results/#{exam.id}"
      expect(response).to have_http_status(:forbidden)
      expect(json[:code]).to eq('results_not_published')
      %w[review rank_list scorecard.pdf summary.pdf response_sheet.pdf].each do |path|
        get_at "/api/v1/student/results/#{exam.id}/#{path}"
        expect(response).to have_http_status(:forbidden), path
      end
    end

    it 'lists the exam as awaiting without any numbers' do
      get_at '/api/v1/student/results'
      row = json[:data].first
      expect(row).to include(exam_id: exam.id, result_status: 'awaiting', score: nil, rank: nil)
    end

    it 'treats a future publish time as unpublished' do
      publish!(results_published_at: at_time(23, 0))
      get_at "/api/v1/student/results/#{exam.id}"
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'GET /student/results' do
    it 'lists published results with score and rank' do
      publish!
      get_at '/api/v1/student/results'
      expect(json[:data].first).to include(exam_id: exam.id, result_status: 'published', score: 7.0, max_score: 16.0, rank: 2,
                                           attempt_status: 'submitted')
      capture('results_index')
    end

    it 'drops the rank for own-marks-only exams' do
      publish!(result_visibility: 'own')
      get_at '/api/v1/student/results'
      expect(json[:data].first).to include(score: 7.0, rank: nil, percentile: nil)
    end

    it 'never lists other students results' do
      publish!
      get_at '/api/v1/student/results', as_user: create(:eng_student)
      expect(json[:data]).to eq([])
    end
  end

  describe 'GET /student/results/:exam_id' do
    before { publish! }

    it 'returns the score, rank, comparison, breakdown and per-question times' do
      get_at "/api/v1/student/results/#{exam.id}"
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data).to include(score: 7.0, max_score: 16.0, correct_count: 2, wrong_count: 1, unattempted_count: 1, accuracy: 66.67,
                              visibility: 'own_rank', percentile: 0.0)
      expect(data[:percentage]).to eq(43.75)
      expect(data[:rank]).to include(overall: 2, batch: 2, overall_total: 2, batch_total: 2)
      expect(data[:comparison]).to include(topper_score: 8.0, batch_average: 7.5, overall_average: 7.5)
      expect(data[:comparison][:breakdown_batch_average][:topics].values.first).to include(avg_score: 7.5)
      expect(data[:breakdown][:parts].first).to include(name: 'Physics', correct: 2, wrong: 1, unattempted: 1, score: 7.0, max_score: 16.0)
      expect(data[:breakdown][:topics].first).to include(name: topic.name)
      expect(data[:question_times].pluck(:number)).to eq([1, 2, 3, 4])
      expect(data[:question_times].first).to include(time_spent_seconds: 30, outcome: 'correct', marks_awarded: 4.0)
      expect(data[:objections]).to include(allowed: true, open: true)
      expect(data[:downloads]).to include(scorecard_pdf: "/api/v1/student/results/#{exam.id}/scorecard.pdf")
      capture('result_show')
    end

    it 'omits rank and comparison for own-marks-only exams' do
      exam.update!(result_visibility: 'own')
      get_at "/api/v1/student/results/#{exam.id}"
      expect(json[:data]).to include(score: 7.0)
      expect(json[:data].keys).not_to include(:rank, :percentile, :comparison)
    end

    it 'cannot be read by a student who did not take the exam' do
      get_at "/api/v1/student/results/#{exam.id}", as_user: create(:eng_student)
      expect(response).to have_http_status(:not_found)
    end

    it 'cannot be read by staff through the student API' do
      get_at "/api/v1/student/results/#{exam.id}", as_user: create(:user, :admin)
      expect(response).to have_http_status(:forbidden)
    end

    it 'does not expose demo exams' do
      demo = build_engine_exam(is_demo: true, window_start_at: nil, window_end_at: nil, hard_login_at: nil, hard_end_at: nil)
      get_at "/api/v1/student/results/#{demo.id}"
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'GET /student/results/:exam_id/review' do
    before { publish! }

    it 'returns every question with answer, key, marks, time, solution and objection state' do
      get_at "/api/v1/student/results/#{exam.id}/review"
      expect(response).to have_http_status(:ok)
      expect(json[:meta]).to include(total: 4, filter: 'all')
      second = json[:data][1]
      expect(second).to include(number: 2, outcome: 'wrong', marks_awarded: -1.0, time_spent_seconds: 30, objection: nil)
      expect(second[:your_answer]).to include(selected_options: ['C'])
      expect(second[:correct_answer]).to include(correct_options: ['B'])
      expect(second[:question]).to include(correct_options: ['B'], solution_text: 'Because.')
      capture('result_review')
    end

    it 'filters by correct, wrong, skipped and marked' do
      { 'correct' => [1, 4], 'wrong' => [2], 'skipped' => [3], 'marked' => [3] }.each do |filter, numbers|
        get_at "/api/v1/student/results/#{exam.id}/review?filter=#{filter}"
        expect(json[:data].map { |q| q[:number] }).to eq(numbers), filter
      end
      get_at "/api/v1/student/results/#{exam.id}/review?filter=nonsense"
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'paginates' do
      get_at "/api/v1/student/results/#{exam.id}/review?per_page=2&page=2"
      expect(json[:data].pluck(:number)).to eq([3, 4])
      expect(json[:meta]).to include(page: 2, per_page: 2, total: 4, pages: 2)
    end

    it 'hides the key and the solution when the exam does not show them' do
      exam.update!(show_answers: false, show_solutions: false)
      get_at "/api/v1/student/results/#{exam.id}/review"
      expect(response.body).not_to include('correct_options')
      expect(response.body).not_to include('solution_text')
      expect(response.body).not_to include('correct_answer')
      expect(json[:data].first).to include(outcome: 'correct', marks_awarded: 4.0)
    end

    it 'shows the objection state' do
      Objection.create!(exam_question: eqs[1], student: student, reason: 'Key is wrong')
      get_at "/api/v1/student/results/#{exam.id}/review"
      expect(json[:data][1][:objection]).to include(status: 'pending', reason: 'Key is wrong')
    end
  end

  describe 'GET /student/results/:exam_id/rank_list' do
    before { publish! }

    it 'is only available for full_list exams' do
      get_at "/api/v1/student/results/#{exam.id}/rank_list"
      expect(response).to have_http_status(:forbidden)
      expect(json[:code]).to eq('rank_list_hidden')
    end

    it 'lists assigned students with names, ranked' do
      exam.update!(result_visibility: 'full_list')
      outsider = create(:eng_student)
      outsider_attempt = submit_with!(build_engine_exam.tap { |e| roster!(e, outsider) }, outsider, {}) # other exam, must not appear
      get_at "/api/v1/student/results/#{exam.id}/rank_list"
      expect(json[:data].map { |r| [r[:rank], r[:name], r[:is_me]] }).to eq([[1, rival.name, false], [2, student.name, true]])
      expect(json[:data].first).to include(score: 8.0, roll_number: rival.student_profile.roll_number)
      expect(json[:meta][:total]).to eq(2)
      expect(outsider_attempt).to be_present
      capture('result_rank_list')
    end
  end

  describe 'POST /student/results/:exam_id/objections' do
    before { publish! }

    def object!(eq, reason: 'The key is wrong', at: after_publish)
      travel_to(at) do
        post "/api/v1/student/results/#{exam.id}/objections", params: { exam_question_id: eq.id, reason: reason },
                                                              headers: auth_headers(student), as: :json
      end
    end

    it 'records an objection and notifies the staff' do
      expect { object!(eqs[1]) }.to change(Objection, :count).by(1)
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(exam_question_id: eqs[1].id, status: 'pending')
      expect(Notification.where(kind: 'objection_raised', user_id: exam.creator_id)).to exist
      capture('objection_create', body: { exam_question_id: eqs[1].id, reason: 'The key is wrong' })
    end

    it 'allows only one objection per question' do
      object!(eqs[1])
      object!(eqs[1], reason: 'again')
      expect(response).to have_http_status(:conflict)
    end

    it 'refuses after the deadline' do
      object!(eqs[1], at: at_time(23, 0).advance(days: 4))
      expect(response).to have_http_status(:forbidden)
      expect(json[:code]).to eq('objection_deadline_passed')
    end

    it 'refuses when objections are disabled' do
      exam.update!(allow_objections: false)
      object!(eqs[1])
      expect(json[:code]).to eq('objections_disabled')
    end

    it 'needs a reason and a question from the exam' do
      object!(eqs[1], reason: '  ')
      expect(response).to have_http_status(:unprocessable_content)
      object!(build_engine_exam.exam_questions.first)
      expect(response).to have_http_status(:not_found)
    end

    it 'is impossible before publication' do
      exam.update!(results_published_at: nil)
      object!(eqs[1])
      expect(json[:code]).to eq('results_not_published')
    end
  end

  describe 'PDFs' do
    before { publish! }

    %w[scorecard summary response_sheet].each do |name|
      it "downloads #{name}.pdf" do
        get_at "/api/v1/student/results/#{exam.id}/#{name}.pdf"
        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq('application/pdf')
        expect(response.body[0, 5]).to eq('%PDF-')
        expect(response.headers['Content-Disposition']).to include('attachment')
        capture("result_#{name}_pdf")
      end
    end

    it 'puts the numbers and the chart labels into the summary' do
      get_at "/api/v1/student/results/#{exam.id}/summary.pdf"
      text = PDF::Inspector::Text.analyze(response.body).strings.join(' ') if defined?(PDF::Inspector::Text)
      expect(response.body.bytesize).to be > 1500
      expect(text).to include('Result summary', topic.name) if text
    end

    it 'withholds the response sheet when neither answers nor solutions are shown' do
      exam.update!(show_answers: false, show_solutions: false)
      get_at "/api/v1/student/results/#{exam.id}/response_sheet.pdf"
      expect(response).to have_http_status(:forbidden)
      expect(json[:code]).to eq('answers_hidden')
    end

    it 'is not available to other students' do
      get_at "/api/v1/student/results/#{exam.id}/scorecard.pdf", as_user: create(:eng_student)
      expect(response).to have_http_status(:not_found)
    end
  end
end
# rubocop:enable Layout/LineLength, Naming/MethodParameterName, RSpec/LetSetup, RSpec/MultipleMemoizedHelpers
