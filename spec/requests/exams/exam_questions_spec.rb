# rubocop:disable RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Exam questions API', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:world) { build_taxonomy(chapters: 2, topics_per_chapter: 1) }
  let(:topic) { world[:topics].values.first.first }
  let(:exam) do
    create(:xb_exam, creator: admin, total_questions: 6, marks_per_question: 4, total_marks: 24, negative_marking: true, negative_marks: 1)
  end
  let!(:part) { create(:xb_part, exam: exam, subject: world[:subject], question_count: 6, position: 0) }
  let(:base) { "/api/v1/exams/#{exam.id}/questions" }
  let(:headers) { auth_headers(admin) }

  describe 'POST /exams/:id/questions' do
    it 'adds ready objective questions with default marks, in order', doc: 'exams_questions_add' do
      qs = bank(topic, easy: 2, hard: 1)
      post base, params: { part_id: part.id, question_ids: qs.map(&:id) }, headers: headers
      expect(response).to have_http_status(:created)
      expect(json[:data].pluck(:exam_question_id).size).to eq(3)
      expect(json[:data].first).to include(position: 1, source: 'manual', locked: false, marks: 4.0, negative_marks: 1.0, rule_key: nil)
      expect(exam.exam_questions.order(:position).pluck(:position)).to eq([1, 2, 3])
      expect(exam.exam_questions.pluck(:question_version_id)).to match_array(qs.map(&:current_version_id))
      expect(exam.reload.selection_mode).to eq('manual')
      expect(AuditLog.where(action: 'exam.questions_added').count).to eq(1)
    end

    it 'rejects subjective, draft and unknown questions and duplicates' do
      subj = create(:xb_question, :subjective, topic: topic)
      draft = create(:xb_question, :draft, topic: topic)
      ok = bank(topic, easy: 1).first
      post base, params: { part_id: part.id, question_ids: [subj.id, draft.id, 0, ok.id] }, headers: headers
      expect(response).to have_http_status(422)
      expect(json[:errors].join(' ')).to include('subjective').and include('not ready').and include('does not exist')
      expect(exam.exam_questions.count).to eq(0)

      post base, params: { part_id: part.id, question_ids: [ok.id] }, headers: headers
      expect(response).to have_http_status(:created)
      post base, params: { part_id: part.id, question_ids: [ok.id] }, headers: headers
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('already in this exam')
      post base, params: { part_id: part.id, question_ids: [ok.id, ok.id] }, headers: headers
      expect(response).to have_http_status(422)
    end

    it 'uses part-specific marks and zero negative for numerical questions' do
      part.update!(marks_per_question: 2, negative_marks: 0.5)
      q = bank(topic, answer_type: 'numerical', easy: 1).first
      s = bank(topic, easy: 1).first
      post base, params: { part_id: part.id, question_ids: [q.id, s.id] }, headers: headers
      by_q = json[:data].index_by { |i| i[:question][:question_id] }
      expect(by_q[q.id]).to include(marks: 2.0, negative_marks: 0.0)
      expect(by_q[s.id]).to include(marks: 2.0, negative_marks: 0.5)
    end

    it 'rejects a question from another subject than the part' do
      other = bank(create(:topic), easy: 1).first
      post base, params: { part_id: part.id, question_ids: [other.id] }, headers: headers
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('different subject')
    end

    it 'limits teachers to their own exams and subjects' do
      qs = bank(topic, easy: 1)
      own = create(:xb_exam, creator: teacher)
      own_part = create(:xb_part, exam: own, subject: world[:subject])
      post "/api/v1/exams/#{own.id}/questions", params: { part_id: own_part.id, question_ids: qs.map(&:id) }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      teacher.teacher_subjects.create!(subject: world[:subject])
      post "/api/v1/exams/#{own.id}/questions", params: { part_id: own_part.id, question_ids: qs.map(&:id) }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:created)
      post base, params: { part_id: part.id, question_ids: qs.map(&:id) }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end

    it 'is frozen once the exam is published' do
      exam.update_columns(status: 'published') # rubocop:disable Rails/SkipsModelValidations
      post base, params: { part_id: part.id, question_ids: bank(topic, easy: 1).map(&:id) }, headers: headers
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('frozen')
    end
  end

  describe 'GET /exams/:id/questions' do
    it 'returns the review list in exam order with key, solution, tags and bank stats', doc: 'exams_questions_index' do
      qs = bank(topic, medium: 2)
      qs.first.update!(tags: %w[pyq], source: 'NEET 2021', usage_count: 3, last_used_at: 2.days.ago, attempt_count: 10, correct_count: 4)
      qs.each_with_index { |q, i| create(:xb_exam_question, exam: exam, exam_part: part, question: q, position: 2 - i) }
      get base, headers: headers
      expect(response).to have_http_status(:ok)
      first = json[:data].first
      expect(first[:question][:question_id]).to eq(qs.last.id)
      second = json[:data].last
      expect(second).to include(:exam_question_id, :position, :locked, :source, :rule_key)
      expect(second[:part]).to eq(id: part.id, name: part.name)
      expect(second[:question]).to include(answer_type: 'single', difficulty: 'medium', correct_options: ['A'], marks: 4.0,
                                           display_mode: 'text')
      expect(second[:question]).to include(:solution_text, :options)
      expect(second[:tags]).to include(difficulty: 'medium', source: 'NEET 2021', labels: ['pyq'])
      expect(second[:tags][:topic]).to eq(id: topic.id, name: topic.name)
      expect(second).to include(accuracy: 40.0, usage_count: 3)
      expect(second[:last_used_at]).to be_present
      expect(json[:meta][:total]).to eq(2)
    end

    it 'shows the effective key (override) and follows the question\'s current version while drafting' do
      q = bank(topic, easy: 1).first
      eq = create(:xb_exam_question, exam: exam, exam_part: part, question: q, key_override: { 'correct_options' => ['C'] })
      v2 = QuestionVersion.create!(question: q, version_number: 2, display_mode: 'text', question_text: 'Edited', correct_options: ['B'],
                                   option_count: 4)
      q.update_columns(current_version_id: v2.id) # rubocop:disable Rails/SkipsModelValidations
      get base, headers: headers
      item = json[:data].first
      expect(item).to include(key_overridden: true)
      expect(item[:question]).to include(question_version_id: v2.id, question_text: 'Edited', correct_options: ['C'])
      expect(eq.reload.question_version_id).to eq(v2.id)
    end

    it 'filters by part' do
      other_part = create(:xb_part, exam: exam, position: 1)
      create(:xb_exam_question, exam: exam, exam_part: part)
      create(:xb_exam_question, exam: exam, exam_part: other_part)
      get base, params: { part_id: other_part.id }, headers: headers
      expect(json[:data].size).to eq(1)
    end
  end

  describe 'DELETE /exams/:id/questions/:id' do
    it 'removes a question and closes the gap in positions' do
      eqs = bank(topic, easy: 3).each_with_index.map do |q, i|
        create(:xb_exam_question, exam: exam, exam_part: part, question: q, position: i + 1)
      end
      delete "#{base}/#{eqs[1].id}", headers: headers
      expect(response).to have_http_status(:no_content)
      expect(exam.exam_questions.order(:position).pluck(:id, :position)).to eq([[eqs[0].id, 1], [eqs[2].id, 2]])
    end

    it '404s for a question of another exam' do
      other = create(:xb_exam_question)
      delete "#{base}/#{other.id}", headers: headers
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'PATCH /exams/:id/questions/reorder' do
    let!(:eqs) do
      bank(topic, easy: 3).each_with_index.map do |q, i|
        create(:xb_exam_question, exam: exam, exam_part: part, question: q, position: i + 1)
      end
    end

    it 'sets the global order', doc: 'exams_questions_reorder' do
      patch "#{base}/reorder", params: { ids: [eqs[2].id, eqs[0].id, eqs[1].id] }, headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data].map { |r| [r[:exam_question_id], r[:position]] }).to eq([[eqs[2].id, 1], [eqs[0].id, 2], [eqs[1].id, 3]])
    end

    it 'groups by part and can move a question to another part' do
      part2 = create(:xb_part, exam: exam, position: 1)
      patch "#{base}/reorder", params: { ids: [eqs[0].id, eqs[1].id, eqs[2].id], moves: [{ id: eqs[0].id, part_id: part2.id }] },
                               headers: headers
      expect(json[:data].map do |r|
        [r[:exam_question_id], r[:part_id]]
      end).to eq([[eqs[1].id, part.id], [eqs[2].id, part.id], [eqs[0].id, part2.id]])
    end

    it 'puts omitted ids at the end and rejects unknown ones' do
      patch "#{base}/reorder", params: { ids: [eqs[2].id] }, headers: headers
      expect(json[:data].pluck(:exam_question_id)).to eq([eqs[2].id, eqs[0].id, eqs[1].id])
      patch "#{base}/reorder", params: { ids: [0] }, headers: headers
      expect(response).to have_http_status(422)
    end
  end

  describe 'lock / unlock / marks' do
    let!(:xq) { create(:xb_exam_question, exam: exam, exam_part: part, question: bank(topic, easy: 1).first, marks: 4) }

    it 'locks and unlocks' do
      post "#{base}/#{xq.id}/lock", headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(locked: true)
      post "#{base}/#{xq.id}/unlock", headers: headers
      expect(json[:data]).to include(locked: false)
      expect(AuditLog.where(action: %w[exam.question_locked exam.question_unlocked]).count).to eq(2)
    end

    it 'overrides marks and can reset them to the exam default' do
      patch "#{base}/#{xq.id}", params: { marks: 2.5, negative_marks: 0.25 }, headers: headers
      expect(json[:data]).to include(marks: 2.5, negative_marks: 0.25, marks_overridden: true)
      patch "#{base}/#{xq.id}", params: { reset: true }, headers: headers
      expect(json[:data]).to include(marks: 4.0, negative_marks: 1.0, marks_overridden: false)
      patch "#{base}/#{xq.id}", params: { marks: -1 }, headers: headers
      expect(response).to have_http_status(422)
      patch "#{base}/#{xq.id}", params: { marks: 'abc' }, headers: headers
      expect(response).to have_http_status(422)
    end

    it 'is frozen after publishing' do
      exam.update_columns(status: 'published') # rubocop:disable Rails/SkipsModelValidations
      post "#{base}/#{xq.id}/lock", headers: headers
      expect(response).to have_http_status(422)
      patch "#{base}/#{xq.id}", params: { marks: 1 }, headers: headers
      expect(response).to have_http_status(422)
    end

    it 'is not available to other teachers or students' do
      post "#{base}/#{xq.id}/lock", headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      post "#{base}/#{xq.id}/lock", headers: auth_headers(create(:student_user))
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'PUT /exams/:id/questions/:id/key' do
    let(:question) { bank(topic, easy: 1).first }
    let!(:xq) { create(:xb_exam_question, exam: exam, exam_part: part, question: question) }

    it 'stores a key override for this exam only', doc: 'exams_questions_key' do
      put "#{base}/#{xq.id}/key", params: { correct_options: ['c'] }, headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(key_overridden: true)
      expect(json[:data][:question]).to include(correct_options: ['C'])
      expect(xq.reload.key_override).to eq('correct_options' => ['C'])
      expect(question.reload.versions.count).to eq(1)
    end

    it 'also creates a new question version when also_update_question=true' do
      put "#{base}/#{xq.id}/key", params: { correct_options: ['B'], also_update_question: true }, headers: headers
      expect(response).to have_http_status(:ok)
      question.reload
      expect(question.versions.count).to eq(2)
      expect(question.current_version).to have_attributes(version_number: 2, correct_options: ['B'],
                                                          question_text: question.versions.first.question_text)
      expect(question.current_version.change_note).to include('Answer key fixed from exam')
      expect(xq.reload.question_version_id).to eq(question.current_version_id)
    end

    it 'validates the key' do
      put "#{base}/#{xq.id}/key", params: { correct_options: %w[A B] }, headers: headers
      expect(response).to have_http_status(422)
      put "#{base}/#{xq.id}/key", params: { correct_options: ['Z'] }, headers: headers
      expect(response).to have_http_status(422)
      put "#{base}/#{xq.id}/key", params: {}, headers: headers
      expect(response).to have_http_status(422)
    end

    it 'handles numerical answers with a range' do
      num = bank(topic, answer_type: 'numerical', easy: 1).first
      neq = create(:xb_exam_question, exam: exam, exam_part: part, question: num)
      put "#{base}/#{neq.id}/key", params: { numeric_min: 9.5, numeric_max: 10.5 }, headers: headers
      expect(json[:data][:question]).to include(numeric_min: 9.5, numeric_max: 10.5)
      put "#{base}/#{neq.id}/key", params: { numeric_min: 11, numeric_max: 10 }, headers: headers
      expect(response).to have_http_status(422)
    end
  end

  describe 'POST /exams/:id/questions/:id/replace' do
    let!(:xq) { create(:xb_exam_question, exam: exam, exam_part: part, question: bank(topic, easy: 1).first, locked: true) }

    it 'replaces randomly from the same topic and difficulty', doc: 'exams_questions_replace' do
      candidates = bank(topic, easy: 3)
      post "#{base}/#{xq.id}/replace", params: { mode: 'random' }, headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(exam_question_id: xq.id, locked: true, source: 'random')
      expect(candidates.map(&:id)).to include(json[:data][:question][:question_id])
    end

    it 'replaces manually and validates the mode' do
      other = bank(topic, hard: 1).first
      post "#{base}/#{xq.id}/replace", params: { mode: 'manual', question_id: other.id }, headers: headers
      expect(json[:data][:question][:question_id]).to eq(other.id)
      expect(json[:data]).to include(source: 'manual')
      post "#{base}/#{xq.id}/replace", params: { mode: 'sideways' }, headers: headers
      expect(response).to have_http_status(422)
      post "#{base}/#{xq.id}/replace", params: { mode: 'manual' }, headers: headers
      expect(response).to have_http_status(422)
      post "#{base}/#{xq.id}/replace", params: {}, headers: headers
      expect(response).to have_http_status(422)
    end
  end
end
# rubocop:enable RSpec/MultipleMemoizedHelpers
