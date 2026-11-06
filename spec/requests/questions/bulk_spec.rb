# rubocop:disable Layout/LineLength, RSpec/IndexedLet, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Question bulk operations', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:headers) { auth_headers(admin) }
  let(:topic) { create(:topic) }
  let(:exam) { create(:target_exam) }

  describe 'POST /questions/bulk_update' do
    let!(:q1) { create(:question, topic: topic, tags: %w[a batch:zzz]) }
    let!(:q2) { create(:question, topic: topic, tags: %w[a b]) }
    let!(:foreign) { create(:question) }

    it 'retags, changes difficulty and sets target exams' do
      post '/api/v1/questions/bulk_update', headers: headers, as: :json,
                                            params: { ids: [q1.id, q2.id], changes: { difficulty: 'hard', add_tags: ['c'], remove_tags: ['a'], add_target_exam_ids: [exam.id] } }
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to eq(updated_ids: [q1.id, q2.id], failed: [])
      expect(q1.reload).to have_attributes(difficulty: 'hard', tags: %w[batch:zzz c], target_exams: [exam])
      expect(q2.reload.tags).to eq(%w[b c])
      expect(AuditLog.where(action: 'question.bulk_updated').count).to eq(1)
    end

    it 'replaces tags and target exams, changes topic and archives' do
      other = create(:topic)
      post '/api/v1/questions/bulk_update', headers: headers, as: :json,
                                            params: { ids: [q1.id], changes: { tags: ['only'], target_exam_ids: [exam.id], topic_id: other.id } }
      expect(q1.reload).to have_attributes(tags: %w[batch:zzz only], topic_id: other.id)

      post '/api/v1/questions/bulk_update', headers: headers, as: :json, params: { ids: [q1.id, q2.id], changes: { status: 'archived' } }
      expect(json[:data][:updated_ids]).to eq([q1.id, q2.id])
      expect([q1, q2].map { |q| q.reload.status }).to eq(%w[archived archived])
    end

    it 'reports per-question failures without stopping the rest' do
      teacher.teacher_subjects.create!(subject: topic.chapter.section.subject)
      post '/api/v1/questions/bulk_update', headers: auth_headers(teacher), as: :json,
                                            params: { ids: [q1.id, foreign.id, 0], changes: { difficulty: 'easy' } }
      expect(json[:data][:updated_ids]).to eq([q1.id])
      expect(json[:data][:failed]).to eq([{ id: foreign.id, errors: ['You may not edit questions of this subject.'] },
                                          { id: 0, errors: ['Question not found.'] }])
      expect(foreign.reload.difficulty).to eq('medium')
    end

    it 'reports invalid changes per question, such as marking incomplete questions ready' do
      post '/api/v1/questions/bulk_update', headers: headers, as: :json, params: { ids: [q1.id], changes: { status: 'ready' } }
      expect(json[:data][:failed].first[:id]).to eq(q1.id)
      expect(json[:data][:failed].first[:errors].join).to include('target exam')
      expect(q1.reload).to be_draft
    end

    it 'validates the request' do
      post '/api/v1/questions/bulk_update', headers: headers, as: :json, params: { ids: [], changes: { difficulty: 'easy' } }
      expect(response).to have_http_status(422)
      post '/api/v1/questions/bulk_update', headers: headers, as: :json, params: { ids: [q1.id], changes: { nope: 1 } }
      expect(json[:errors].first).to include('Unsupported changes: nope')
      post '/api/v1/questions/bulk_update', headers: headers, as: :json, params: { ids: [q1.id] }
      expect(response).to have_http_status(422)
      post '/api/v1/questions/bulk_update', headers: auth_headers(create(:user, :student)), as: :json,
                                            params: { ids: [q1.id], changes: { difficulty: 'easy' } }
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST /questions/bulk_upload' do
    it 'creates a draft per file and returns the batch token' do
      post '/api/v1/questions/bulk_upload', headers: headers,
                                            params: { files: [tiny_png_upload('one.png'), tiny_png_upload('two.png')], topic_id: topic.id,
                                                      target_exam_ids: [exam.id], difficulty: 'easy', tags: ['pyq'], source: 'NEET 2024', year: 2024 }
      expect(response).to have_http_status(:created)
      data = json[:data]
      expect(data[:count]).to eq(2)
      expect(data[:upload_batch]).to match(/\A[a-z0-9]{10}\z/)
      expect(data[:created].map do |c|
        c.slice(:filename, :sequence)
      end).to eq([{ filename: 'one.png', sequence: 1 }, { filename: 'two.png', sequence: 2 }])

      q = Question.find(data[:created].first[:id])
      expect(q).to have_attributes(status: 'draft', difficulty: 'easy', source: 'NEET 2024', year: 2024,
                                   tags: ['pyq', "batch:#{data[:upload_batch]}"])
      expect(q.target_exams).to eq([exam])
      expect(q.current_version.question_image).to be_attached
    end

    it 'asks for topic_id and files' do
      post '/api/v1/questions/bulk_upload', headers: headers, params: { files: [tiny_png_upload] }
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('topic_id is required')
      post '/api/v1/questions/bulk_upload', headers: headers, params: { topic_id: topic.id }
      expect(response).to have_http_status(422)
      expect(Question.count).to eq(0)
    end

    it 'rejects non-image files and unassigned teachers' do
      post '/api/v1/questions/bulk_upload', headers: headers,
                                            params: { files: [text_upload('x', name: 'a.png', type: 'image/png')], topic_id: topic.id }
      expect(response).to have_http_status(422)
      post '/api/v1/questions/bulk_upload', headers: auth_headers(teacher), params: { files: [tiny_png_upload], topic_id: topic.id }
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'GET /questions/tagging_queue' do
    let!(:batch) do
      Questions::BulkUpload.call(user: admin, files: Array.new(3) { |i| tiny_png_upload("q#{i}.png") }, defaults: { topic_id: topic.id })
    end
    let(:ids) { batch.created.pluck(:id) }

    it 'lists the drafts of a batch in upload order with queue position and neighbours' do
      get '/api/v1/questions/tagging_queue', params: { upload_batch: batch.upload_batch }, headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data].pluck(:id)).to eq(ids)
      expect(json[:data].pluck(:position)).to eq([1, 2, 3])
      expect(json[:data].first[:upload_batch]).to eq(batch.upload_batch)
      expect(json[:data].first[:tags]).to eq([])
      expect(json[:meta][:queue]).to eq(total: 3, current_id: ids[0], position: 1, previous_id: nil, next_id: ids[1])

      get '/api/v1/questions/tagging_queue', params: { upload_batch: batch.upload_batch, current_id: ids[1] }, headers: headers
      expect(json[:meta][:queue]).to eq(total: 3, current_id: ids[1], position: 2, previous_id: ids[0], next_id: ids[2])
    end

    it 'needs an upload, keeps to one person, and drops saved questions and paginates' do
      get '/api/v1/questions/tagging_queue', headers: headers
      expect(response).to have_http_status(:unprocessable_content)

      other = create(:user, :admin)
      create(:question, topic: topic, created_by: other)
      get '/api/v1/questions/tagging_queue', params: { upload_batch: batch.upload_batch }, headers: auth_headers(other)
      expect(json[:data]).to be_empty
      get '/api/v1/questions/tagging_queue', params: { upload_batch: batch.upload_batch, uploader_id: admin.id }, headers: auth_headers(other)
      expect(json[:data].pluck(:id)).to eq(ids)

      Questions::Update.call(question: Question.find(ids[0]), user: admin,
                             attrs: { status: 'ready', question_text: 'x', correct_options: ['A'], target_exam_ids: [exam.id] })
      get '/api/v1/questions/tagging_queue', params: { upload_batch: batch.upload_batch, current_id: ids[0], per_page: 1, page: 2 },
                                             headers: headers
      expect(json[:meta]).to include(page: 2, per_page: 1, total: 2, pages: 2)
      expect(json[:data].first).to include(id: ids[2], position: 2)
      expect(json[:meta][:queue]).to include(total: 2, previous_id: nil, next_id: ids[1])
    end

    it 'does not let a teacher open another person\'s queue' do
      teacher.teacher_subjects.create!(subject: topic.chapter.section.subject)
      get '/api/v1/questions/tagging_queue', params: { upload_batch: batch.upload_batch, uploader_id: admin.id }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      get '/api/v1/questions/tagging_queue', params: { upload_batch: batch.upload_batch }, headers: auth_headers(teacher)
      expect(json[:data]).to be_empty
    end

    it 'is forbidden for students' do
      get '/api/v1/questions/tagging_queue', params: { upload_batch: batch.upload_batch }, headers: auth_headers(create(:user, :student))
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST /questions/answer_key_import' do
    let!(:batch) do
      Questions::BulkUpload.call(user: admin, files: Array.new(3) { |i| tiny_png_upload("q#{i}.png") },
                                 defaults: { topic_id: topic.id, target_exam_ids: [exam.id] })
    end

    it 'applies a CSV key by upload order and reports row errors' do
      file = text_upload("sequence,answer\n1,B\n2,Z\n3,D\n", name: 'key.csv', type: 'text/csv')
      post '/api/v1/questions/answer_key_import', params: { file: file, upload_batch: batch.upload_batch }, headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(upload_batch: batch.upload_batch, applied: 2, total_rows: 3)
      expect(json[:data][:errors]).to eq([{ row: 3, sequence: 2, error: 'Option Z is not one of A/B/C/D.' }])
      expect(Question.find(batch.created[0][:id]).current_version.correct_options).to eq(['B'])
      expect(Question.find(batch.created[2][:id]).current_version.correct_options).to eq(['D'])
    end

    it 'validates the file' do
      post '/api/v1/questions/answer_key_import', params: { upload_batch: batch.upload_batch }, headers: headers
      expect(response).to have_http_status(422)
      bad = text_upload("a,b\n1,2\n", name: 'key.csv', type: 'text/csv')
      post '/api/v1/questions/answer_key_import', params: { file: bad, upload_batch: batch.upload_batch }, headers: headers
      expect(json[:errors].first).to include('columns "sequence" and "answer"')
    end

    it 'is forbidden for students' do
      post '/api/v1/questions/answer_key_import', headers: auth_headers(create(:user, :student))
      expect(response).to have_http_status(:forbidden)
    end
  end
end
# rubocop:enable Layout/LineLength, RSpec/IndexedLet, RSpec/MultipleMemoizedHelpers
