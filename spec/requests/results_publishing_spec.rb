# rubocop:disable RSpec/MessageSpies, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Result publishing (staff)', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:student) { create(:eng_student) }
  let(:exam) do
    build_engine_exam(creator: teacher, negative_marking: true, negative_marks: 1,
                      parts: [{ questions: [{ type: 'single', key: ['A'], negative: 1 }, { type: 'single', key: ['B'], negative: 1 }] }])
  end
  let(:eqs) { exam.exam_questions.order(:position).to_a }
  let!(:attempt) do
    roster!(exam, student)
    submit_with!(exam, student, { eqs[0] => ['A'], eqs[1] => ['A'] })
  end

  def post_as(user, path)
    travel_to(at_time(18, 0)) { post "/api/v1/exams/#{exam.id}/results/#{path}", headers: auth_headers(user) }
  end

  describe 'POST publish' do
    it 'rejects students and teachers who do not own the exam' do
      post_as(student, 'publish')
      expect(response).to have_http_status(:forbidden)
      post_as(create(:user, :teacher), 'publish')
      expect(response).to have_http_status(:forbidden)
      expect(exam.reload.results_published_at).to be_nil
    end

    it 'publishes, notifies students and parents, and is idempotent' do
      expect(Notifications::Broadcast).to receive(:call).with(hash_including(kind: 'result_published',
                                                                             parents: true)).once.and_call_original
      post_as(teacher, 'publish')
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(results_published: true, results_count: 1, notified: 1, already_published: false)
      expect(exam.reload.results_published_at).to eq(at_time(18, 0))
      expect(Notification.where(user_id: student.id, kind: 'result_published').count).to eq(1)
      expect(AuditLog.where(action: 'results.publish', auditable_id: exam.id)).to exist
      capture('staff_results_publish')

      post_as(teacher, 'publish')
      expect(json[:data]).to include(already_published: true, notified: 0)
      expect(Notification.where(user_id: student.id, kind: 'result_published').count).to eq(1)
    end

    it 're-evaluates before publishing, so stale results are corrected' do
      eqs[1].update!(key_override: { 'correct_options' => ['A'] })
      expect(attempt.result.score).to eq(3)
      post_as(admin, 'publish')
      expect(attempt.result.reload.score).to eq(8)
    end

    it 'refuses demo exams' do
      demo = build_engine_exam(is_demo: true, window_start_at: nil, window_end_at: nil, hard_login_at: nil, hard_end_at: nil)
      travel_to(at_time(18, 0)) { post "/api/v1/exams/#{demo.id}/results/publish", headers: auth_headers(admin) }
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe 'POST unpublish' do
    it 'hides the results again and switches to manual publishing so the scheduler does not undo it' do
      exam.update!(result_publish_mode: 'scheduled', result_publish_at: at_time(16, 0))
      post_as(admin, 'publish')
      post_as(admin, 'unpublish')
      expect(json[:data]).to include(results_published: false, result_publish_mode: 'manual')
      travel_to(at_time(19, 0)) { ResultPublisherJob.perform_now }
      expect(exam.reload.results_published_at).to be_nil
      capture('staff_results_unpublish')
    end
  end

  describe 'POST reevaluate' do
    it 'tells nobody before the results are published' do
      eqs[1].update!(key_override: { 'correct_options' => ['A'] })
      post_as(teacher, 'reevaluate')
      expect(json[:data]).to include(evaluated: 1, changed: 0, notified: 0)
      expect(Notification.where(kind: 'result_updated')).to be_empty
    end

    it 'tells only the students whose score changed, once results are published' do
      post_as(teacher, 'publish')
      post_as(teacher, 'reevaluate')
      expect(json[:data]).to include(changed: 0, notified: 0)
      expect(Notification.where(user_id: student.id, kind: 'result_updated')).to be_empty

      eqs[1].update!(key_override: { 'correct_options' => ['A'] })
      post_as(teacher, 'reevaluate')
      expect(json[:data]).to include(evaluated: 1, changed: 1, notified: 1, results_published: true)
      expect(attempt.result.reload.score).to eq(8)
      expect(Notification.where(user_id: student.id, kind: 'result_updated').count).to eq(1)
    end

    it 'recomputes results and ranks after a key change' do
      eqs[1].update!(key_override: { 'correct_options' => ['A'] })
      post_as(teacher, 'reevaluate')
      expect(json[:data]).to include(evaluated: 1)
      expect(attempt.result.reload).to have_attributes(score: 8, evaluation_version: 2, rank_overall: 1)
      capture('staff_results_reevaluate')
    end
  end
end
# rubocop:enable RSpec/MessageSpies, RSpec/MultipleMemoizedHelpers
