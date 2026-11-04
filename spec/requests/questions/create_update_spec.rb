# rubocop:disable Layout/LineLength, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Questions create / update', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:student) { create(:user, :student) }
  let(:topic) { create(:topic) }
  let(:exam) { create(:target_exam) }
  let(:grade) { create(:grade, level: 11) }
  let(:headers) { auth_headers(admin) }

  describe 'POST /api/v1/questions' do
    let(:params) do
      { topic_id: topic.id, nature: 'objective', answer_type: 'single', difficulty: 'hard', target_exam_ids: [exam.id], grade_ids: [grade.id],
        source: 'NEET 2023', year: 2023, tags: %w[pyq algae], correct_options: ['C'], question_image: tiny_png_upload,
        reference_images: [tiny_png_upload('ref.png')], solution_text: 'Because', solution_image: tiny_png_upload('sol.png'), status: 'ready' }
    end

    it 'creates a question with version 1 from a multipart form' do
      expect { post '/api/v1/questions', params: params, headers: headers }.to have_enqueued_job(QuestionOcrJob)
      expect(response).to have_http_status(:created)
      data = json[:data]
      expect(data).to include(status: 'ready', difficulty: 'hard', source: 'NEET 2023', year: 2023, tags: %w[pyq algae], ocr_status: 'pending',
                              version_number: 1, can_edit: true)
      expect(data[:subject][:id]).to eq(topic.chapter.section.subject_id)
      expect(data[:section][:id]).to eq(topic.chapter.section_id)
      expect(data[:chapter][:id]).to eq(topic.chapter_id)
      expect(data[:topic]).to eq(id: topic.id, name: topic.name)
      expect(data[:target_exams]).to eq([{ id: exam.id, name: exam.name }])
      expect(data[:grade_ids]).to eq([grade.id])
      expect(data[:question_image_url]).to be_present
      expect(data[:version]).to include(version_number: 1, answer_key: { correct_options: ['C'], numeric_answer: nil, numeric_min: nil, numeric_max: nil },
                                        solution_text: 'Because')
      expect(data[:version][:reference_images].size).to eq(1)
      expect(data[:version][:original_image_url]).to be_present
      expect(data[:version][:solution_image_url]).to be_present
      expect(data[:versions].size).to eq(1)
      expect(Question.find(data[:id]).current_version_id).to eq(data[:version][:id])
      expect(AuditLog.where(action: 'question.created').count).to eq(1)
    end

    it 'defaults to a draft and accepts options entered separately (multipart, with images)' do
      post '/api/v1/questions', headers: headers, params: {
        topic_id: topic.id, option_mode: 'separate', question_text: 'Pick one', correct_options: 'B', display_mode: 'both',
        options: [{ label: 'A', body_text: 'one' }, { label: 'B', image: tiny_png_upload('b.png') }, { label: 'C', body_text: 'three' },
                  { label: 'D', body_text: 'four' }]
      }
      expect(response).to have_http_status(:created)
      expect(json[:data][:status]).to eq('draft')
      options = json[:data][:version][:options]
      expect(options.pluck(:label)).to eq(%w[A B C D])
      expect(options.find { |o| o[:label] == 'B' }[:image_url]).to be_present
      expect(options.first).to include(body_text: 'one', image_url: nil)
      expect(json[:data][:version]).to include(display_mode: 'both', option_mode: 'separate')
    end

    it 'accepts a JSON body with numerical answers' do
      post '/api/v1/questions', params: { topic_id: topic.id, answer_type: 'numerical', numeric_min: 2.5, numeric_max: 3, question_text: 'x',
                                          target_exam_ids: [exam.id], status: 'ready' }, headers: headers, as: :json
      expect(response).to have_http_status(:created)
      expect(json[:data][:version][:answer_key]).to include(numeric_min: 2.5, numeric_max: 3.0, correct_options: [])
    end

    it 'returns clear 422 messages for an incomplete ready question' do
      post '/api/v1/questions', params: { topic_id: topic.id, status: 'ready', answer_type: 'multiple' }, headers: headers
      expect(response).to have_http_status(422)
      expect(json[:errors]).to include(a_string_matching(/at least 1 correct option/), a_string_matching(/question image or question text/),
                                       a_string_matching(/target exam/))
      expect(Question.count).to eq(0)
    end

    it 'requires a topic and rejects files that are not images' do
      post '/api/v1/questions', params: { question_text: 'x' }, headers: headers
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('topic_id')

      post '/api/v1/questions', params: { topic_id: topic.id, question_image: text_upload('hi', name: 'a.png', type: 'image/png') },
                                headers: headers
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('question_image must be')
    end

    it 'lets a teacher create only in assigned subjects' do
      post '/api/v1/questions', params: { topic_id: topic.id }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)

      teacher.teacher_subjects.create!(subject: topic.chapter.section.subject)
      post '/api/v1/questions', params: { topic_id: topic.id }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:created)
      expect(json[:data][:created_by][:id]).to eq(teacher.id)
    end

    it 'is forbidden for students and anonymous users' do
      post '/api/v1/questions', params: { topic_id: topic.id }, headers: auth_headers(student)
      expect(response).to have_http_status(:forbidden)
      post '/api/v1/questions', params: { topic_id: topic.id }
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'PATCH /api/v1/questions/:id' do
    let!(:question) do
      Questions::Create.call(user: admin, attrs: { topic_id: topic.id, target_exam_ids: [exam.id], correct_options: ['A'], question_text: 'Stem',
                                                   question_image: tiny_png_upload, tags: ['one'] })
    end

    it 'updates metadata without a new version' do
      other = create(:topic)
      patch "/api/v1/questions/#{question.id}", params: { tags: %w[x y], difficulty: 'easy', topic_id: other.id, source: 'JEE 2020', year: 2020 },
                                                headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(tags: %w[x y], difficulty: 'easy', source: 'JEE 2020', year: 2020, version_number: 1)
      expect(json[:data][:topic][:id]).to eq(other.id)
      expect(json[:data][:subject][:id]).to eq(other.chapter.section.subject_id)
      expect(question.reload.versions.count).to eq(1)
    end

    it 'creates a new version for key and content changes, keeping change_note and the attachments' do
      old_version = question.current_version
      patch "/api/v1/questions/#{question.id}",
            params: { correct_options: ['D'], solution_text: 'Explained', change_note: 'key was wrong' }, headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data][:version_number]).to eq(2)
      expect(json[:data][:version]).to include(change_note: 'key was wrong', solution_text: 'Explained')
      expect(json[:data][:version][:answer_key][:correct_options]).to eq(['D'])
      expect(json[:data][:versions].pluck(:version_number)).to eq([1, 2])
      expect(json[:data][:version][:question_image_url]).to be_present
      expect(question.reload.current_version.question_image.blob).to eq(old_version.question_image.blob)
      expect(old_version.reload.correct_options).to eq(['A'])
      expect(AuditLog.where(action: 'question.updated').last.metadata).to include('new_version' => 2, 'change_note' => 'key was wrong')
    end

    it 'accepts a replacement image as multipart and queues OCR' do
      expect do
        patch "/api/v1/questions/#{question.id}", params: { question_image: tiny_png_upload('v2.png') }, headers: headers
      end.to have_enqueued_job(QuestionOcrJob)
      expect(json[:data]).to include(version_number: 2, ocr_status: 'pending')
    end

    it 'returns 422 when the change leaves a ready question without a key' do
      patch "/api/v1/questions/#{question.id}", params: { status: 'ready' }, headers: headers
      expect(response).to have_http_status(:ok)
      patch "/api/v1/questions/#{question.id}", params: { correct_options: [] }, headers: headers
      expect(response).to have_http_status(422)
      expect(json[:errors].join(' ')).to include('exactly 1')
      expect(question.reload.versions.count).to eq(1)
    end

    it 'enforces teacher subject assignment' do
      patch "/api/v1/questions/#{question.id}", params: { difficulty: 'easy' }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:not_found)
      teacher.teacher_subjects.create!(subject: question.subject)
      patch "/api/v1/questions/#{question.id}", params: { difficulty: 'easy' }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:ok)
      expect(json[:data][:difficulty]).to eq('easy')
    end

    it 'returns 404 for unknown questions and 403 for students' do
      patch '/api/v1/questions/0', params: { difficulty: 'easy' }, headers: headers
      expect(response).to have_http_status(:not_found)
      patch "/api/v1/questions/#{question.id}", params: { difficulty: 'easy' }, headers: auth_headers(student)
      expect(response).to have_http_status(:forbidden)
    end
  end
end
# rubocop:enable Layout/LineLength, RSpec/MultipleMemoizedHelpers
