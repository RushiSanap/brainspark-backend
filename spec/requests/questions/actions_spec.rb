# rubocop:disable Layout/LineLength, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Question actions', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:headers) { auth_headers(admin) }
  let(:topic) { create(:topic) }
  let(:exam) { create(:target_exam) }
  let!(:question) do
    Questions::Create.call(user: admin, attrs: { topic_id: topic.id, target_exam_ids: [exam.id], correct_options: ['A'], question_text: 'Stem',
                                                 question_image: tiny_png_upload })
  end

  describe 'POST /questions/:id/mark_ready' do
    it 'marks a complete draft ready' do
      post "/api/v1/questions/#{question.id}/mark_ready", headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data][:status]).to eq('ready')
      expect(AuditLog.where(action: 'question.marked_ready').count).to eq(1)
    end

    it 'explains what is missing for an incomplete draft' do
      incomplete = Questions::Create.call(user: admin, attrs: { topic_id: topic.id })
      post "/api/v1/questions/#{incomplete.id}/mark_ready", headers: headers
      expect(response).to have_http_status(422)
      expect(json[:errors]).to include(a_string_matching(/exactly 1/), a_string_matching(/question image or question text/),
                                       a_string_matching(/target exam/))
      expect(incomplete.reload).to be_draft
    end

    it 'does not reach a question of a subject the teacher does not teach' do
      post "/api/v1/questions/#{question.id}/mark_ready", headers: auth_headers(teacher)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST /questions/:id/flag_review' do
    it 'flags with a reason, for any staff member who can see the question' do
      teacher.teacher_subjects.create!(subject: question.subject)
      post "/api/v1/questions/#{question.id}/flag_review", params: { reason: 'Key looks wrong' }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(status: 'needs_review', review_reason: 'Key looks wrong')
    end

    it 'requires a reason' do
      post "/api/v1/questions/#{question.id}/flag_review", headers: headers
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('reason')
    end

    it 'goes back to ready via mark_ready, which clears the reason' do
      post "/api/v1/questions/#{question.id}/flag_review", params: { reason: 'x' }, headers: headers
      post "/api/v1/questions/#{question.id}/mark_ready", headers: headers
      expect(json[:data]).to include(status: 'ready', review_reason: nil)
    end
  end

  describe 'archive / unarchive' do
    it 'archives and restores to ready when the question is complete' do
      post "/api/v1/questions/#{question.id}/mark_ready", headers: headers
      post "/api/v1/questions/#{question.id}/archive", headers: headers
      expect(json[:data][:status]).to eq('archived')
      expect(question.reload.archived_at).to be_present
      get '/api/v1/questions', headers: headers
      expect(json[:data]).to be_empty

      post "/api/v1/questions/#{question.id}/unarchive", headers: headers
      expect(json[:data][:status]).to eq('ready')
      expect(question.reload.archived_at).to be_nil
    end

    it 'restores an incomplete question as draft and refuses to unarchive a live one' do
      incomplete = Questions::Create.call(user: admin, attrs: { topic_id: topic.id })
      post "/api/v1/questions/#{incomplete.id}/archive", headers: headers
      post "/api/v1/questions/#{incomplete.id}/unarchive", headers: headers
      expect(json[:data][:status]).to eq('draft')
      post "/api/v1/questions/#{incomplete.id}/unarchive", headers: headers
      expect(response).to have_http_status(422)
    end

    it 'limits teachers to their subjects' do
      post "/api/v1/questions/#{question.id}/archive", headers: auth_headers(teacher)
      expect(response).to have_http_status(:not_found)
      teacher.teacher_subjects.create!(subject: question.subject)
      post "/api/v1/questions/#{question.id}/archive", headers: auth_headers(teacher)
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'DELETE /questions/:id' do
    it 'deletes a never-used question with its versions' do
      delete "/api/v1/questions/#{question.id}", headers: headers
      expect(response).to have_http_status(:no_content)
      expect(Question.exists?(question.id)).to be(false)
      expect(QuestionVersion.where(question_id: question.id)).to be_empty
      expect(AuditLog.where(action: 'question.deleted').count).to eq(1)
    end

    it 'deletes a Ready question that was never used in an exam' do
      question.update!(status: 'ready')
      delete "/api/v1/questions/#{question.id}", headers: headers
      expect(response).to have_http_status(:no_content)
      expect(Question.exists?(question.id)).to be(false)
    end

    it 'refuses a Ready question that was used in an exam, until it is archived; an archived used one is refused for good' do
      question.update!(status: 'ready', usage_count: 1)
      delete "/api/v1/questions/#{question.id}", headers: headers
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('Archive it instead')

      post "/api/v1/questions/#{question.id}/archive", headers: headers
      delete "/api/v1/questions/#{question.id}", headers: headers
      expect(response).to have_http_status(:conflict)
      expect(Question.exists?(question.id)).to be(true)
    end

    it 'never deletes an archived question that was used in an exam' do
      question.update!(status: 'archived', usage_count: 2)
      delete "/api/v1/questions/#{question.id}", headers: headers
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to eq('This question has been used in an exam and cannot be deleted.')
      expect(Question.exists?(question.id)).to be(true)
    end

    it 'refuses a question used in an exam (409) and a question with usage_count' do
      question.update!(usage_count: 1)
      delete "/api/v1/questions/#{question.id}", headers: headers
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('Archive it instead')

      question.update!(usage_count: 0)
      exam_record = Exam.create!(title: 'Mock', creator: admin, duration_minutes: 60)
      part = ExamPart.create!(exam: exam_record, name: 'A')
      ExamQuestion.create!(exam: exam_record, exam_part: part, question: question, question_version: question.current_version)
      delete "/api/v1/questions/#{question.id}", headers: headers
      expect(response).to have_http_status(:conflict)
      expect(Question.exists?(question.id)).to be(true)
    end

    it 'lets teachers delete only their own questions in their subjects' do
      teacher.teacher_subjects.create!(subject: question.subject)
      delete "/api/v1/questions/#{question.id}", headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)

      own = Questions::Create.call(user: teacher, attrs: { topic_id: topic.id })
      delete "/api/v1/questions/#{own.id}", headers: auth_headers(teacher)
      expect(response).to have_http_status(:no_content)
    end
  end

  describe 'POST /questions/:id/ocr' do
    it 'queues OCR again' do
      question.update_columns(ocr_status: 'failed') # rubocop:disable Rails/SkipsModelValidations
      expect do
        post "/api/v1/questions/#{question.id}/ocr",
             headers: headers
      end.to have_enqueued_job(QuestionOcrJob).with(question.id, question.current_version_id)
      expect(response).to have_http_status(:accepted)
      expect(json[:data][:ocr_status]).to eq('pending')
    end

    it 'does not reach a question of a subject the teacher does not teach' do
      post "/api/v1/questions/#{question.id}/ocr", headers: auth_headers(teacher)
      expect(response).to have_http_status(:not_found)
    end
  end
end
# rubocop:enable Layout/LineLength, RSpec/MultipleMemoizedHelpers
