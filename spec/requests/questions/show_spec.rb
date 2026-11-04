# rubocop:disable Layout/LineLength, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Question detail, versions, preview and duplicates', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:headers) { auth_headers(admin) }
  let(:topic) { create(:topic) }
  let(:exam) { create(:target_exam) }
  let!(:question) do
    Questions::Create.call(user: admin, attrs: { topic_id: topic.id, target_exam_ids: [exam.id], correct_options: ['B'], question_text: 'What is agar?',
                                                 question_image: tiny_png_upload, reference_images: [tiny_png_upload('ref.png')],
                                                 solution_text: 'A jelly', status: 'ready' })
  end

  describe 'GET /api/v1/questions/:id' do
    it 'returns the full detail with version, history, exam usage and stats' do
      Questions::Update.call(question: question, user: admin, attrs: { correct_options: ['C'], change_note: 'fix key' })
      exam_record = Exam.create!(title: 'Mock 1', creator: admin, duration_minutes: 60, window_start_at: Time.zone.parse('2026-11-01 10:00'),
                                 hard_login_at: Time.zone.parse('2026-11-01 10:10'), hard_end_at: Time.zone.parse('2026-11-01 12:00'),
                                 window_end_at: Time.zone.parse('2026-11-01 11:00'))
      part = ExamPart.create!(exam: exam_record, name: 'Part A')
      ExamQuestion.create!(exam: exam_record, exam_part: part, question: question, question_version: question.versions.first)
      question.update!(usage_count: 1, last_used_at: Time.zone.parse('2026-10-20'), attempt_count: 4, correct_count: 3)

      get "/api/v1/questions/#{question.id}", headers: headers
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data[:version]).to include(version_number: 2, change_note: 'fix key', question_text: 'What is agar?', solution_text: 'A jelly')
      expect(data[:version][:answer_key][:correct_options]).to eq(['C'])
      expect(data[:version][:reference_images].first).to include(:id, :url)
      expect(data[:versions].map { |v| v.slice(:version_number, :current, :change_note) })
        .to eq([{ version_number: 1, current: false, change_note: nil }, { version_number: 2, current: true, change_note: 'fix key' }])
      expect(data[:exams]).to eq([{ exam_id: exam_record.id, title: 'Mock 1', status: 'draft', date: '2026-11-01T10:00:00+05:30',
                                    question_version_id: question.versions.first.id }])
      expect(data[:stats]).to eq(usage_count: 1, last_used_at: '2026-10-20T00:00:00+05:30', attempt_count: 4, correct_count: 3,
                                 accuracy: 75.0)
    end

    it 'includes OCR text and suggestions for review' do
      teacher.teacher_subjects.create!(subject: question.subject)
      question.current_version.update!(ocr_text: "Which is a gas?\n(A) Iron\n(B) H2O vapour\n(C) Gold")
      get "/api/v1/questions/#{question.id}", headers: auth_headers(teacher)
      expect(response).to have_http_status(:ok)
      expect(json[:data][:version][:ocr_suggestion]).to eq(
        stem: 'Which is a gas?',
        options: [{ label: 'A', body_text: 'Iron' }, { label: 'B', body_text: '\ce{H2O} vapour' }, { label: 'C', body_text: 'Gold' }]
      )
    end

    it 'is 404 for unknown ids and 403 for students' do
      get '/api/v1/questions/0', headers: headers
      expect(response).to have_http_status(:not_found)
      get "/api/v1/questions/#{question.id}", headers: auth_headers(create(:user, :student))
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'GET /api/v1/questions/:id/versions' do
    it 'lists all versions, newest first' do
      teacher.teacher_subjects.create!(subject: question.subject)
      Questions::Update.call(question: question, user: admin, attrs: { solution_text: 'Second' })
      get "/api/v1/questions/#{question.id}/versions", headers: auth_headers(teacher)
      expect(response).to have_http_status(:ok)
      expect(json[:data].pluck(:version_number)).to eq([2, 1])
      expect(json[:data].pluck(:current)).to eq([true, false])
      expect(json[:data].last[:solution_text]).to eq('A jelly')
    end
  end

  describe 'GET /api/v1/questions/:id/preview' do
    it 'returns the student payload without the key, plus the key for staff' do
      get "/api/v1/questions/#{question.id}/preview", headers: headers
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data).to include(question_id: question.id, answer_type: 'single', display_mode: 'image', option_mode: 'in_image',
                              option_count: 4, number: 1)
      expect(data).not_to include(:correct_options, :solution_text, :numeric_answer)
      expect(data[:question_image_url]).to be_present
      expect(data[:reference_image_urls].size).to eq(1)
      expect(data[:options]).to eq(%w[A B C D].map { |l| { label: l, display_label: l } })
      expect(json[:answer_key]).to include(correct_options: ['B'], numeric_answer: nil, solution_text: 'A jelly')
    end

    it 'previews a given earlier version' do
      first = question.current_version
      Questions::Update.call(question: question, user: admin, attrs: { correct_options: ['D'] })
      get "/api/v1/questions/#{question.id}/preview", params: { version_id: first.id }, headers: headers
      expect(json[:data][:question_version_id]).to eq(first.id)
      expect(json[:answer_key][:correct_options]).to eq(['B'])
    end

    it 'shows separate options as a student would, with text and images' do
      Questions::Update.call(question: question, user: admin, attrs: { option_mode: 'separate', display_mode: 'both',
                                                                       options: [{ label: 'A', body_text: 'one' }, { label: 'B', body_text: 'two' },
                                                                                 { label: 'C', image: tiny_png_upload('c.png') }, { label: 'D', body_text: 'four' }] })
      get "/api/v1/questions/#{question.id}/preview", headers: headers
      options = json[:data][:options]
      expect(options.pluck(:label)).to eq(%w[A B C D])
      expect(options.first).to include(text: 'one', image_url: nil)
      expect(options[2][:image_url]).to be_present
      expect(json[:data][:question_text]).to eq('What is agar?')
    end
  end

  describe 'GET /api/v1/questions/:id/duplicates' do
    it 'returns near duplicates with their similarity score' do
      stem = 'Which of the following algae is used as the source of agar and grows in sea water'
      question.current_version.update!(question_text: stem)
      twin = create(:question, question_text: "#{stem} near the coast")
      create(:question, question_text: 'Unrelated geometry question about the angles of a triangle')

      get "/api/v1/questions/#{question.id}/duplicates", headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data].size).to eq(1)
      expect(json[:data].first[:question][:id]).to eq(twin.id)
      expect(json[:data].first[:similarity]).to be_between(0.5, 1.0)
    end

    it 'returns an empty list when there is nothing similar' do
      get "/api/v1/questions/#{question.id}/duplicates", headers: headers
      expect(json[:data]).to eq([])
    end
  end
end
# rubocop:enable Layout/LineLength, RSpec/MultipleMemoizedHelpers
