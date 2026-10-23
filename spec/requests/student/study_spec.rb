# rubocop:disable RSpec/MultipleMemoizedHelpers
require 'rails_helper'

# Progress, bookmarks and wrong-question practice.
RSpec.describe 'Student study tools', type: :request do
  let(:batch) { create(:batch) }
  let(:student) { create(:eng_student, batch: batch) }
  let(:weak_topic) { create(:topic, name: 'Tissues') }
  let(:strong_topic) { create(:topic, name: 'Cells') }
  let(:exam) do
    build_engine_exam(negative_marking: true, negative_marks: 1,
                      parts: [{ name: 'Biology', questions: [{ type: 'single', key: ['A'], topic: weak_topic, negative: 1 },
                                                             { type: 'single', key: ['A'], topic: weak_topic, negative: 1 },
                                                             { type: 'single', key: ['A'], topic: strong_topic, negative: 1 }] }])
  end
  let(:eqs) { exam.exam_questions.order(:position).to_a }

  before do
    roster!(exam, student)
    submit_with!(exam, student, { eqs[0] => ['B'], eqs[1] => ['C'], eqs[2] => ['A'] })
  end

  def get_as(path, user = student, at: at_time(18, 0))
    travel_to(at) { get path, headers: auth_headers(user) }
  end

  def post_as(path, body, user = student, at: at_time(18, 0))
    travel_to(at) { post path, params: body, headers: auth_headers(user), as: :json }
  end

  describe 'GET /student/progress' do
    it 'is empty before any result is published' do
      get_as '/api/v1/student/progress'
      expect(json[:data]).to eq(exams: [], weak_topics: [])
    end

    it 'shows score trend, percentile and weak topics (accuracy under 50 percent) once published' do
      exam.update!(results_published_at: at_time(17, 0))
      get_as '/api/v1/student/progress'
      point = json[:data][:exams].first
      expect(point).to include(exam_id: exam.id, score: 2.0, max_score: 12.0, percentage: 16.67, percentile: 0.0)
      expect(point[:batch_average_percentage]).to eq(16.67)
      weak = json[:data][:weak_topics]
      expect(weak.pluck(:name)).to eq(['Tissues'])
      expect(weak.first).to include(attempted: 2, correct: 0, accuracy: 0.0)
      capture('progress')
    end

    it 'leaves out the percentile when only own marks are visible' do
      exam.update!(results_published_at: at_time(17, 0), result_visibility: 'own')
      get_as '/api/v1/student/progress'
      expect(json[:data][:exams].first.keys).not_to include(:percentile, :batch_average_percentage)
    end
  end

  describe 'bookmarks' do
    it 'only accepts questions from exams with published results' do
      post_as '/api/v1/student/bookmarks', { question_id: eqs[0].question_id }
      expect(response).to have_http_status(:forbidden)
      expect(json[:code]).to eq('question_not_available')
    end

    context 'when the results are published' do
      before { exam.update!(results_published_at: at_time(17, 0)) }

      it 'creates, lists and deletes bookmarks, idempotently' do
        post_as '/api/v1/student/bookmarks', { question_id: eqs[0].question_id, note: 'revise' }
        expect(response).to have_http_status(:created)
        expect(json[:data]).to include(question_id: eqs[0].question_id, exam_id: exam.id, note: 'revise')
        bookmark_id = json[:data][:id]
        capture('bookmark_create', body: { question_id: eqs[0].question_id, note: 'revise' })

        post_as '/api/v1/student/bookmarks', { question_id: eqs[0].question_id, note: 'again' }
        expect(response).to have_http_status(:ok)
        expect(Bookmark.where(student_id: student.id).count).to eq(1)

        get_as '/api/v1/student/bookmarks'
        expect(json[:data].size).to eq(1)
        expect(json[:data].first).to include(note: 'again', exam_title: exam.title)
        expect(json[:data].first[:question]).to include(correct_options: ['A'], solution_text: 'Because.')
        capture('bookmarks_index')

        travel_to(at_time(18, 0)) { delete "/api/v1/student/bookmarks/#{bookmark_id}", headers: auth_headers(student) }
        expect(response).to have_http_status(:no_content)
        expect(Bookmark.count).to eq(0)
      end

      it 'hides the key in bookmarked questions when the exam hides answers' do
        exam.update!(show_answers: false, show_solutions: false)
        post_as '/api/v1/student/bookmarks', { question_id: eqs[0].question_id }
        expect(json[:data][:question]).not_to include(:correct_options, :solution_text)
      end

      it 'does not touch other students bookmarks' do
        post_as '/api/v1/student/bookmarks', { question_id: eqs[0].question_id }
        id = json[:data][:id]
        other = create(:eng_student)
        travel_to(at_time(18, 0)) { delete "/api/v1/student/bookmarks/#{id}", headers: auth_headers(other) }
        expect(response).to have_http_status(:not_found)
        get_as '/api/v1/student/bookmarks', other
        expect(json[:data]).to eq([])
      end

      it 'stops showing the question of a bookmark when results get unpublished' do
        post_as '/api/v1/student/bookmarks', { question_id: eqs[0].question_id }
        exam.update!(results_published_at: nil)
        get_as '/api/v1/student/bookmarks'
        expect(json[:data].first[:question]).to be_nil
      end
    end
  end

  describe 'GET /student/practice/wrong_questions' do
    it 'is empty before publication' do
      get_as '/api/v1/student/practice/wrong_questions'
      expect(json[:data]).to eq([])
    end

    it 'lists wrong answers with the answer and solution when allowed' do
      exam.update!(results_published_at: at_time(17, 0))
      get_as '/api/v1/student/practice/wrong_questions'
      expect(json[:data].size).to eq(2)
      first = json[:data].first
      expect(first).to include(outcome: 'wrong', exam: { id: exam.id, title: exam.title })
      expect(first[:your_answer]).to include(selected_options: ['B'])
      expect(first[:correct_answer]).to include(correct_options: ['A'])
      expect(first[:question]).to include(solution_text: 'Because.')
      capture('practice_wrong_questions')
    end

    it 'filters by topic and withholds answers when the exam hides them' do
      exam.update!(results_published_at: at_time(17, 0), show_answers: false, show_solutions: false)
      get_as "/api/v1/student/practice/wrong_questions?topic_id=#{strong_topic.id}"
      expect(json[:data]).to eq([])
      get_as '/api/v1/student/practice/wrong_questions'
      expect(response.body).not_to include('correct_options')
      expect(response.body).not_to include('Because.')
    end

    it 'never shows other students wrong answers' do
      exam.update!(results_published_at: at_time(17, 0))
      get_as '/api/v1/student/practice/wrong_questions', create(:eng_student)
      expect(json[:data]).to eq([])
    end
  end
end
# rubocop:enable RSpec/MultipleMemoizedHelpers
