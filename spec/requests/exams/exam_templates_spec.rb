# rubocop:disable Layout/LineLength
require 'rails_helper'

RSpec.describe 'Exam templates API', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }

  describe 'GET /exam_templates' do
    it 'lists the built-in templates (NEET, MHT-CET PCM, JEE Main) and saved ones', doc: 'exams_templates_index' do
      saved = create(:xb_exam_template, name: 'My weekly test', creator: teacher)
      get '/api/v1/exam_templates', headers: auth_headers(teacher)
      expect(response).to have_http_status(:ok)
      builtin = json[:data].select { |t| t[:builtin] }
      expect(builtin.pluck(:id)).to eq(%w[builtin:neet builtin:mht_cet_pcm builtin:jee_main])
      neet = builtin.first[:config]
      expect(neet).to include(total_questions: 180, total_marks: 720, marks_per_question: 4, negative_marking: true, negative_marks: 1,
                              duration_minutes: 200)
      expect(neet[:parts].map { |p| [p[:name], p[:question_count]] }).to eq([['Physics', 45], ['Chemistry', 45], ['Biology', 90]])
      cet = builtin.second[:config]
      expect(cet).to include(marks_per_question: 1, negative_marking: false)
      expect(cet[:parts].last).to include(name: 'Mathematics', question_count: 50, marks_per_question: 2)
      jee = builtin.third[:config]
      expect(jee).to include(negative_marking: true, negative_marks: 1, numerical_negative: false)
      expect(jee[:parts].count { |p| p[:name].include?('Numerical') }).to eq(3)
      expect(json[:data].last).to include(id: saved.id, name: 'My weekly test', builtin: false,
                                          creator: { id: teacher.id, name: teacher.name })
    end

    it 'requires staff' do
      get '/api/v1/exam_templates', headers: auth_headers(create(:student_user))
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST /exam_templates' do
    it 'saves the pattern of an exam (parts, marking, settings; not questions or schedule)', doc: 'exams_templates_create' do
      subject_record = create(:subject, name: 'Physics')
      exam = create(:xb_exam, :scheduled, creator: admin, total_questions: 20, marks_per_question: 4, total_marks: 80, negative_marking: true, negative_marks: 1,
                                          navigation: 'sequential', calculator: 'basic', instructions: 'Read carefully')
      create(:xb_part, exam: exam, subject: subject_record, name: 'Physics', question_count: 20, marks_per_question: 4)
      post '/api/v1/exam_templates', params: { exam_id: exam.id, name: 'Weekly physics' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      config = json[:data][:config]
      expect(config).to include(total_questions: 20, total_marks: 80.0, negative_marking: true, duration_minutes: 60,
                                instructions: 'Read carefully')
      expect(config[:settings]).to include(navigation: 'sequential', calculator: 'basic')
      expect(config[:parts]).to eq([{ name: 'Physics', subject_id: subject_record.id, subject_name: 'Physics', question_count: 20, duration_minutes: nil, shares_timer: false,
                                      marks_per_question: 4.0, negative_marks: nil }])
      expect(config).not_to include(:window_start_at)
      expect(json[:data]).to include(name: 'Weekly physics', builtin: false)
      expect(AuditLog.where(action: 'exam_template.created').count).to eq(1)
    end

    it 'can be used to create a new exam' do
      subject_record = create(:subject, name: 'Physics')
      exam = create(:xb_exam, creator: admin, total_questions: 10, marks_per_question: 2, total_marks: 20, duration_minutes: 30)
      create(:xb_part, exam: exam, subject: subject_record, name: 'Physics', question_count: 10)
      post '/api/v1/exam_templates', params: { exam_id: exam.id, name: 'T' }, headers: auth_headers(admin)
      post '/api/v1/exams', params: { title: 'From template', template_id: json[:data][:id] }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(total_questions: 10, total_marks: 20.0, duration_minutes: 30)
      expect(json[:data][:parts].first).to include(name: 'Physics', question_count: 10, subject: { id: subject_record.id, name: 'Physics' })
      post '/api/v1/exams', params: { title: 'Unknown', template_id: 0 }, headers: auth_headers(admin)
      expect(response).to have_http_status(:not_found)
    end

    it 'only for exams the caller manages' do
      other = create(:xb_exam, creator: admin)
      post '/api/v1/exam_templates', params: { exam_id: other.id, name: 'x' }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      post '/api/v1/exam_templates', params: { exam_id: other.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end
  end

  describe 'PATCH and DELETE /exam_templates/:id' do
    let!(:template) { create(:xb_exam_template, creator: teacher, name: 'Old') }

    it 'lets the owner (or an admin) rename and edit the config' do
      patch "/api/v1/exam_templates/#{template.id}", params: { name: 'New', config: { total_questions: 25, parts: [] } },
                                                     headers: auth_headers(teacher), as: :json
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(name: 'New')
      expect(json[:data][:config]).to include(total_questions: 25)
      patch "/api/v1/exam_templates/#{template.id}", params: { name: '' }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(422)
      patch "/api/v1/exam_templates/#{template.id}", params: { name: 'Hijack' }, headers: auth_headers(create(:user, :teacher)), as: :json
      expect(response).to have_http_status(:forbidden)
    end

    it 'deletes saved templates, but only for the owner or an admin' do
      delete "/api/v1/exam_templates/#{template.id}", headers: auth_headers(create(:user, :teacher))
      expect(response).to have_http_status(:forbidden)
      delete "/api/v1/exam_templates/#{template.id}", headers: auth_headers(teacher)
      expect(response).to have_http_status(:no_content)
      expect(ExamTemplate.exists?(template.id)).to be(false)
      other = create(:xb_exam_template)
      delete "/api/v1/exam_templates/#{other.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:no_content)
      delete '/api/v1/exam_templates/0', headers: auth_headers(admin)
      expect(response).to have_http_status(:not_found)
    end
  end
end
# rubocop:enable Layout/LineLength
