# rubocop:disable RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Objection resolution API', type: :request do
  let!(:world) { AnalyticsWorld.tiny }
  let(:exam) { world.exam }
  let(:admin_headers) { auth_headers(world.admin) }
  let(:teacher_headers) { auth_headers(world.teacher) }
  let(:q3) { world.eq(3) }
  let!(:objection_a) { create(:an_objection, exam_question: q3, student: world.student(3), reason: 'Option A is also right') }
  let!(:objection_b) { create(:an_objection, exam_question: q3, student: world.student(4), reason: 'Ambiguous wording') }
  let!(:objection_c) { create(:an_objection, exam_question: q3, student: world.student(6), reason: 'Key is wrong') }
  let!(:objection_other) { create(:an_objection, exam_question: world.eq(2), student: world.student(5), reason: 'Typo in the stem') }

  before do
    exam.update!(allow_objections: true)
    allow(Evaluation::ReevaluateExam).to receive(:call)
  end

  def resolve(objection, params, headers: admin_headers)
    post "/api/v1/objections/#{objection.id}/resolve", params: params, headers: headers
  end

  describe 'GET /exams/:id/objections' do
    it 'groups objections by question with counts, students and reasons' do
      get "/api/v1/exams/#{exam.id}/objections", headers: admin_headers
      expect(response).to have_http_status(:ok)
      groups = json[:data]
      expect(groups.pluck(:number)).to eq([2, 3])
      g3 = groups.last
      expect(g3).to include(exam_question_id: q3.id, count: 3, pending_count: 3, status: 'pending', answer_type: 'single',
                            chapter: 'Optics', dropped_mode: 'none', key_changed: false)
      expect(g3[:objections].map do |o|
        [o[:student][:name], o[:reason]]
      end).to eq([['Student 3', 'Option A is also right'], ['Student 4', 'Ambiguous wording'],
                  ['Student 6', 'Key is wrong']])
      expect(g3[:objections].first).to include(status: 'pending', resolution_note: nil, resolved_by: nil)
      expect(g3[:objections].first[:student]).to include(roll_number: 'R003', batch: { id: world.batch(:a).id, name: 'Batch A' })
      expect(g3[:question]).to include(correct_options: ['C'])
    end

    it 'filters by status and limits a teacher to their batches' do
      get "/api/v1/exams/#{exam.id}/objections?status=dropped", headers: admin_headers
      expect(json[:data]).to eq([])
      get "/api/v1/exams/#{exam.id}/objections", headers: teacher_headers
      expect(json[:data].pluck(:count)).to eq([2]) # only Q3 has batch A objectors (S3, S4)
      get "/api/v1/exams/#{exam.id}/objections?status=bogus", headers: admin_headers
      expect(response).to have_http_status(422)
    end

    it 'enforces the permission matrix' do
      get "/api/v1/exams/#{exam.id}/objections", headers: auth_headers(world.other_teacher)
      expect(response).to have_http_status(:forbidden)
      get "/api/v1/exams/#{exam.id}/objections", headers: auth_headers(world.student(3))
      expect(response).to have_http_status(:forbidden)
      get "/api/v1/exams/#{exam.id}/objections"
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST /objections/:id/resolve' do
    it 'change_key: overrides the key, resolves every pending objection of the question and re-evaluates once' do
      resolve(objection_a, { resolution: 'change_key', correct_options: ['a'], note: 'Key A confirmed by the committee' })
      expect(response).to have_http_status(:ok)
      expect(q3.reload.key_override).to eq('correct_options' => ['A'])
      expect(q3.effective_key[:correct_options]).to eq(['A'])
      expect(Objection.where(exam_question: q3).pluck(:status).uniq).to eq(['key_changed'])
      expect(objection_a.reload).to have_attributes(resolution_note: 'Key A confirmed by the committee', resolved_by_id: world.admin.id)
      expect(objection_a.resolved_at).to be_present
      expect(objection_other.reload.status).to eq('pending')
      expect(Evaluation::ReevaluateExam).to have_received(:call).with(exam: exam).once
      data = json[:data]
      expect(data[:objection]).to include(id: objection_a.id, status: 'key_changed', resolution_note: 'Key A confirmed by the committee')
      expect(data[:resolved_objection_ids]).to contain_exactly(objection_a.id, objection_b.id, objection_c.id)
      expect(data).to include(reevaluated: true)
      expect(data[:exam_question]).to include(id: q3.id, key_override: { correct_options: ['A'] }, dropped_mode: 'none')
    end

    it 'tells every student who finished the exam (in-app only) and audits the change' do
      resolve(objection_b, { resolution: 'change_key', correct_options: ['B'], note: 'Updated' })
      notes = Notification.where(kind: 'answer_key_changed')
      expect(notes.pluck(:user_id)).to match_array((1..10).map { |n| world.student(n).id })
      expect(notes.first).to have_attributes(emailed_at: nil)
      expect(notes.first.title).to include('NEET Mock 11')
      expect(notes.first.body).to include('Question 3').and include('Updated')
      expect(notes.first.data).to include('exam_id' => exam.id, 'exam_question_id' => q3.id, 'resolution' => 'change_key')
      audit = AuditLog.find_by!(action: 'objection.change_key')
      expect(audit).to have_attributes(actor_id: world.admin.id, auditable_type: 'ExamQuestion', auditable_id: q3.id)
      expect(audit.changeset).to include('resolution' => 'change_key')
      expect(audit.changeset.dig('after', 'key_override')).to eq('correct_options' => ['B'])
      expect(audit.metadata).to include('objection_id' => objection_b.id)
    end

    it 'accept_multiple: adds the extra options to the key of a single-answer question' do
      resolve(objection_a, { resolution: 'accept_multiple', correct_options: %w[B a] })
      expect(response).to have_http_status(:ok)
      expect(q3.reload.key_override).to eq('correct_options' => %w[A B C])
      expect(q3.effective_key).to include(correct_options: %w[A B C])
      expect(q3.question_version.correct_options).to eq(['C'])
      expect(Objection.where(exam_question: q3).pluck(:status).uniq).to eq(['multiple_accepted'])
      expect(Evaluation::ReevaluateExam).to have_received(:call).once
    end

    it 'accept_multiple twice merges the accepted options' do
      resolve(objection_a, { resolution: 'accept_multiple', correct_options: ['A'] })
      late = create(:an_objection, exam_question: q3, student: world.student(9))
      resolve(late, { resolution: 'accept_multiple', correct_options: %w[B C] })
      expect(q3.reload.key_override).to eq('correct_options' => %w[A B C])
    end

    it 'drop: gives full marks or excludes the question' do
      resolve(objection_a, { resolution: 'drop', dropped_mode: 'excluded' })
      expect(q3.reload.dropped_mode).to eq('excluded')
      expect(Objection.where(exam_question: q3).pluck(:status).uniq).to eq(['dropped'])
      resolve(objection_other, { resolution: 'drop' })
      expect(world.eq(2).reload.dropped_mode).to eq('full_marks')
      expect(Evaluation::ReevaluateExam).to have_received(:call).twice
      resolve(create(:an_objection, exam_question: world.eq(1), student: world.student(8)), { resolution: 'drop', dropped_mode: 'maybe' })
      expect(response).to have_http_status(422)
    end

    it 'reject: closes the objections, changes nothing and does not re-evaluate' do
      resolve(objection_a, { resolution: 'reject', note: 'The key is correct.' })
      expect(response).to have_http_status(:ok)
      expect(q3.reload).to have_attributes(key_override: nil, dropped_mode: 'none')
      expect(Objection.where(exam_question: q3).pluck(:status).uniq).to eq(['rejected'])
      expect(Evaluation::ReevaluateExam).not_to have_received(:call)
      expect(json[:data][:reevaluated]).to be(false)
      expect(Notification.where(kind: 'answer_key_changed')).to be_empty
      notes = Notification.where(kind: 'objection_resolved')
      expect(notes.pluck(:user_id)).to contain_exactly(world.student(3).id, world.student(4).id, world.student(6).id)
      expect(notes.first.body).to include('The key is correct.')
    end

    it 'validates option labels and the key shape' do
      resolve(objection_a, { resolution: 'change_key' })
      expect(response).to have_http_status(422)
      resolve(objection_a, { resolution: 'change_key', correct_options: ['Z'] })
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('Unknown option')
      resolve(objection_a, { resolution: 'change_key', correct_options: %w[A B] })
      expect(response).to have_http_status(422) # single answer question
      resolve(objection_a, { resolution: 'accept_multiple', correct_options: ['C'] })
      expect(response).to have_http_status(422) # already correct
      resolve(objection_a, { resolution: 'teleport' })
      expect(response).to have_http_status(422)
      resolve(objection_a, {})
      expect(response).to have_http_status(422)
      expect(objection_a.reload.status).to eq('pending')
      expect(Evaluation::ReevaluateExam).not_to have_received(:call)
    end

    it 'accepts a multiple-choice key with several options' do
      q3.question.update!(answer_type: 'multiple')
      resolve(objection_a, { resolution: 'change_key', correct_options: %w[C A] })
      expect(response).to have_http_status(:ok)
      expect(q3.reload.key_override).to eq('correct_options' => %w[A C])
    end

    it 'handles numerical questions' do
      numeric = create(:an_objection, exam_question: world.eq(5), student: world.student(9))
      resolve(numeric, { resolution: 'change_key', numeric_answer: '41.5' })
      expect(response).to have_http_status(:ok)
      expect(world.eq(5).reload.key_override).to eq('numeric_answer' => 41.5, 'numeric_min' => nil, 'numeric_max' => nil)
      expect(world.eq(5).effective_key).to include(numeric_answer: 41.5, numeric_min: nil)
      expect(json[:data][:exam_question][:key]).to eq(correct_options: [], numeric_answer: 41.5, numeric_min: nil, numeric_max: nil)
      another = create(:an_objection, exam_question: world.eq(5), student: world.student(10))
      resolve(another, { resolution: 'change_key', numeric_min: 40, numeric_max: 43 })
      expect(world.eq(5).reload.key_override).to eq('numeric_answer' => nil, 'numeric_min' => 40.0, 'numeric_max' => 43.0)
      third = create(:an_objection, exam_question: world.eq(5), student: world.student(1))
      resolve(third, { resolution: 'change_key', numeric_min: 44, numeric_max: 43 })
      expect(response).to have_http_status(422)
      resolve(third, { resolution: 'change_key', numeric_min: 44 })
      expect(response).to have_http_status(422)
      resolve(third, { resolution: 'accept_multiple', correct_options: ['A'] })
      expect(response).to have_http_status(422)
    end

    it 'refuses accept_multiple on a multiple-answer question' do
      q3.question.update!(answer_type: 'multiple')
      resolve(objection_a, { resolution: 'accept_multiple', correct_options: ['A'] })
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('single-answer')
    end

    it 'cannot resolve an objection twice' do
      resolve(objection_a, { resolution: 'reject' })
      resolve(objection_a, { resolution: 'change_key', correct_options: ['A'] })
      expect(response).to have_http_status(:conflict)
      expect(Evaluation::ReevaluateExam).not_to have_received(:call)
    end

    it 're-enables a dropped question when the key is changed' do
      q3.update!(dropped_mode: 'full_marks')
      resolve(objection_a, { resolution: 'change_key', correct_options: ['B'] })
      expect(q3.reload.dropped_mode).to eq('none')
    end

    it 'lets the exam owner resolve (every pending objection, whatever the batch) and nobody else' do
      resolve(objection_a, { resolution: 'change_key', correct_options: ['A'] }, headers: teacher_headers)
      expect(response).to have_http_status(:ok)
      expect(objection_c.reload.status).to eq('key_changed')
      resolve(objection_other, { resolution: 'reject' }, headers: auth_headers(world.other_teacher))
      expect(response).to have_http_status(:forbidden)
      resolve(objection_other, { resolution: 'reject' }, headers: auth_headers(world.student(5)))
      expect(response).to have_http_status(:forbidden)
      expect(objection_other.reload.status).to eq('pending')
      post "/api/v1/objections/#{objection_other.id}/resolve", params: { resolution: 'reject' }
      expect(response).to have_http_status(:unauthorized)
      resolve(Objection.new(id: 0), { resolution: 'reject' })
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST /exams/:id/questions/:exam_question_id/key' do
    let(:url) { "/api/v1/exams/#{exam.id}/questions/#{q3.id}/key" }

    it 'fixes the key directly, resolves pending objections and re-evaluates once' do
      post url, params: { resolution: 'change_key', correct_options: ['D'], note: 'Printing error' }, headers: admin_headers
      expect(response).to have_http_status(:ok)
      expect(q3.reload.key_override).to eq('correct_options' => ['D'])
      expect(Objection.where(exam_question: q3).pluck(:status).uniq).to eq(['key_changed'])
      expect(Evaluation::ReevaluateExam).to have_received(:call).with(exam: exam).once
      expect(json[:data]).to include(reevaluated: true,
                                     resolved_objection_ids: contain_exactly(objection_a.id,
                                                                             objection_b.id, objection_c.id))
      expect(AuditLog.find_by!(action: 'exam_question.key_change_key').actor_id).to eq(world.admin.id)
      expect(Notification.where(kind: 'answer_key_changed').count).to eq(10)
    end

    it 'works without any objection and can reset' do
      free = world.eq(1)
      post "/api/v1/exams/#{exam.id}/questions/#{free.id}/key", params: { resolution: 'drop', dropped_mode: 'excluded' },
                                                                headers: admin_headers
      expect(free.reload.dropped_mode).to eq('excluded')
      post "/api/v1/exams/#{exam.id}/questions/#{free.id}/key", params: { resolution: 'reset' }, headers: admin_headers
      expect(free.reload).to have_attributes(dropped_mode: 'none', key_override: nil)
      expect(Evaluation::ReevaluateExam).to have_received(:call).twice
    end

    it 'does not accept reject and enforces permissions' do
      post url, params: { resolution: 'reject' }, headers: admin_headers
      expect(response).to have_http_status(422)
      post url, params: { resolution: 'change_key', correct_options: ['A'] }, headers: auth_headers(world.other_teacher)
      expect(response).to have_http_status(:forbidden)
      post url, params: { resolution: 'change_key', correct_options: ['A'] }, headers: auth_headers(world.student(1))
      expect(response).to have_http_status(:forbidden)
      post "/api/v1/exams/#{exam.id}/questions/#{create(:an_exam_question).id}/key", params: { resolution: 'reset' }, headers: admin_headers
      expect(response).to have_http_status(:not_found)
      expect(Evaluation::ReevaluateExam).not_to have_received(:call)
    end
  end
end
# rubocop:enable RSpec/MultipleMemoizedHelpers
