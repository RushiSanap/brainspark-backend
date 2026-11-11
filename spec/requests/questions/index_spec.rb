# rubocop:disable Layout/LineLength, RSpec/IndexedLet, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Question bank listing and facets', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:headers) { auth_headers(admin) }

  let(:botany) { create(:section, name: 'Botany', subject: create(:subject, name: 'Biology')) }
  let(:kingdom) { create(:chapter, name: 'Plant Kingdom', section: botany) }
  let(:morphology) { create(:chapter, name: 'Morphology', section: botany) }
  let(:algae) { create(:topic, name: 'Algae', chapter: kingdom) }
  let(:fungi) { create(:topic, name: 'Fungi', chapter: kingdom) }
  let(:roots) { create(:topic, name: 'Roots', chapter: morphology) }
  let(:neet) { create(:target_exam, name: 'NEET') }
  let(:jee) { create(:target_exam, name: 'JEE Main') }

  let!(:q1) do
    create(:question, topic: algae, difficulty: 'easy', status: 'ready', question_text: 'Agar is obtained from red algae', tags: %w[pyq],
                      source: 'NEET 2023', year: 2023, target_exam: neet)
  end
  let!(:q2) { create(:question, topic: algae, difficulty: 'medium', status: 'draft', question_text: 'Chlorophyll types', tags: %w[basic]) }
  let!(:q3) do
    create(:question, :multiple, topic: fungi, difficulty: 'hard', status: 'ready', question_text: 'Mycorrhiza symbiosis', source: 'JEE 2022',
                                 year: 2022, target_exam: jee)
  end
  let!(:q4) { create(:question, topic: roots, difficulty: 'easy', status: 'archived', question_text: 'Root cap') }

  def ids = json[:data].pluck(:id)

  describe 'GET /api/v1/questions' do
    it 'lists rows with all fields, paginated, hiding archived by default' do
      get '/api/v1/questions', params: { per_page: 2 }, headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:meta]).to eq(page: 1, per_page: 2, total: 3, pages: 2)
      row = json[:data].find { |r| r[:id] == q1.id } || json[:data].first
      expect(row.keys).to include(:id, :status, :tags, :difficulty, :nature, :answer_type, :subject, :section, :chapter, :topic, :target_exams,
                                  :usage_count, :last_used_at, :accuracy, :question_image_url, :version_number, :ocr_status)
      get '/api/v1/questions', params: { per_page: 2, page: 2 }, headers: headers
      expect(json[:data].size).to eq(1)
    end

    it 'returns thumbnails for questions with an image' do
      imaged = create(:question, topic: algae, with_image: true)
      get '/api/v1/questions', params: { ids: [imaged.id] }, headers: headers
      expect(json[:data].first[:question_image_url]).to match(%r{\Ahttp://.*/rails/active_storage})
    end

    it 'filters by taxonomy ids (scalar and array forms)' do
      get '/api/v1/questions', params: { topic_id: algae.id }, headers: headers
      expect(ids).to contain_exactly(q1.id, q2.id)
      get '/api/v1/questions', params: { chapter_ids: [kingdom.id, morphology.id] }, headers: headers
      expect(ids).to contain_exactly(q1.id, q2.id, q3.id)
      get '/api/v1/questions', params: { section_id: botany.id, topic_ids: [fungi.id] }, headers: headers
      expect(ids).to eq([q3.id])
      get '/api/v1/questions', params: { subject_id: botany.subject_id }, headers: headers
      expect(ids.size).to eq(3)
    end

    it 'filters by target exam, difficulty, nature, answer type, status and grade' do
      get '/api/v1/questions', params: { target_exam_ids: [neet.id] }, headers: headers
      expect(ids).to eq([q1.id])
      get '/api/v1/questions', params: { difficulty: %w[easy hard] }, headers: headers
      expect(ids).to contain_exactly(q1.id, q3.id)
      get '/api/v1/questions', params: { answer_type: ['multiple'] }, headers: headers
      expect(ids).to eq([q3.id])
      get '/api/v1/questions', params: { nature: 'subjective' }, headers: headers
      expect(ids).to be_empty
      get '/api/v1/questions', params: { status: %w[draft] }, headers: headers
      expect(ids).to eq([q2.id])
      get '/api/v1/questions', params: { status: %w[archived] }, headers: headers
      expect(ids).to eq([q4.id])
      get '/api/v1/questions', params: { include_archived: true }, headers: headers
      expect(ids.size).to eq(4)

      grade = create(:grade, level: 12)
      q2.grades << grade
      get '/api/v1/questions', params: { grade_id: grade.id }, headers: headers
      expect(ids).to eq([q2.id])
    end

    it 'filters by class: the questions tagged with it, and untagged ones whose section is in it' do
      class_of_section = q1.section.grade
      other = create(:grade, level: 12)
      q3.grades << other
      get '/api/v1/questions', params: { grade_id: class_of_section.id, include_archived: true }, headers: headers
      expect(ids).to include(q1.id, q2.id)         # untagged, their section is in the class
      expect(ids).not_to include(q3.id)            # tagged for another class only
      get '/api/v1/questions', params: { grade_id: other.id }, headers: headers
      expect(ids).to eq([q3.id])
      q1.grades << other # tagged now: only the tag counts
      get '/api/v1/questions', params: { grade_id: class_of_section.id }, headers: headers
      expect(ids).not_to include(q1.id)
    end

    it 'filters by source, year, tag and creator' do
      get '/api/v1/questions', params: { source: 'neet' }, headers: headers
      expect(ids).to eq([q1.id])
      get '/api/v1/questions', params: { year: 2022 }, headers: headers
      expect(ids).to eq([q3.id])
      get '/api/v1/questions', params: { tag: 'basic' }, headers: headers
      expect(ids).to eq([q2.id])
      q1.update!(created_by: teacher)
      get '/api/v1/questions', params: { created_by_id: teacher.id }, headers: headers
      expect(ids).to eq([q1.id])
    end

    it 'filters by creation date' do
      q1.update_columns(created_at: Time.zone.parse('2026-01-10 10:00')) # rubocop:disable Rails/SkipsModelValidations
      get '/api/v1/questions', params: { created_from: '2026-01-10', created_to: '2026-01-10' }, headers: headers
      expect(ids).to eq([q1.id])
      get '/api/v1/questions', params: { created_to: '2026-01-09' }, headers: headers
      expect(ids).to be_empty
      get '/api/v1/questions', params: { created_from: 'not a date' }, headers: headers
      expect(response).to have_http_status(422)
    end

    it 'filters by usage: used, last_used_before, accuracy' do
      q1.update!(usage_count: 3, last_used_at: Time.zone.parse('2026-02-01'), attempt_count: 10, correct_count: 3)
      q3.update!(usage_count: 1, last_used_at: Time.zone.parse('2026-09-01'), attempt_count: 10, correct_count: 9)
      get '/api/v1/questions', params: { used: true }, headers: headers
      expect(ids).to contain_exactly(q1.id, q3.id)
      get '/api/v1/questions', params: { used: false }, headers: headers
      expect(ids).to eq([q2.id])
      get '/api/v1/questions', params: { last_used_before: '2026-06-01' }, headers: headers
      expect(ids).to contain_exactly(q1.id, q2.id)
      get '/api/v1/questions', params: { accuracy_min: 50 }, headers: headers
      expect(ids).to eq([q3.id])
      get '/api/v1/questions', params: { accuracy_max: 50 }, headers: headers
      expect(ids).to eq([q1.id])
      expect(json[:data].first[:accuracy]).to eq(30.0)
    end

    it 'searches question text, OCR text, tags and source (all words must match)' do
      q2.current_version.update!(ocr_text: 'Phycology notes about pigments')
      get '/api/v1/questions', params: { q: 'agar' }, headers: headers
      expect(ids).to eq([q1.id])
      get '/api/v1/questions', params: { q: 'PIGMENTS phycology' }, headers: headers
      expect(ids).to eq([q2.id])
      get '/api/v1/questions', params: { q: 'basic' }, headers: headers
      expect(ids).to eq([q2.id])
      get '/api/v1/questions', params: { q: 'JEE 2022' }, headers: headers
      expect(ids).to eq([q3.id])
      get '/api/v1/questions', params: { q: 'agar zebra' }, headers: headers
      expect(ids).to be_empty
      get '/api/v1/questions', params: { q: "100%_'; DROP" }, headers: headers
      expect(response).to have_http_status(:ok)
      get '/api/v1/questions', params: { q: q3.id.to_s }, headers: headers
      expect(ids).to include(q3.id)
    end

    it 'supports usable_in_exams, ids and exclude_ids' do
      q1.update!(answer_type: 'single')
      get '/api/v1/questions', params: { usable_in_exams: true }, headers: headers
      expect(ids).to contain_exactly(q1.id, q3.id)
      get '/api/v1/questions', params: { usable_in_exams: true, exclude_ids: [q1.id] }, headers: headers
      expect(ids).to eq([q3.id])
      get '/api/v1/questions', params: { ids: [q2.id, q3.id] }, headers: headers
      expect(ids).to contain_exactly(q2.id, q3.id)
      subjective = create(:question, :subjective, topic: algae, status: 'ready')
      get '/api/v1/questions', params: { usable_in_exams: true }, headers: headers
      expect(ids).not_to include(subjective.id)
    end

    it 'sorts by each supported field' do
      q1.update!(usage_count: 5, last_used_at: 2.days.ago, attempt_count: 10, correct_count: 9)
      q3.update!(usage_count: 1, last_used_at: 1.day.ago, attempt_count: 10, correct_count: 2)
      get '/api/v1/questions', params: { sort: 'usage_count', dir: 'desc' }, headers: headers
      expect(ids.first).to eq(q1.id)
      get '/api/v1/questions', params: { sort: 'last_used_at', dir: 'desc' }, headers: headers
      expect(ids.first(2)).to eq([q3.id, q1.id])
      get '/api/v1/questions', params: { sort: 'accuracy', dir: 'asc' }, headers: headers
      expect(ids.first(2)).to eq([q3.id, q1.id])
      get '/api/v1/questions', params: { sort: 'difficulty', dir: 'asc' }, headers: headers
      expect(ids.last).to eq(q3.id)
      get '/api/v1/questions', params: { sort: 'created_at', dir: 'asc' }, headers: headers
      expect(ids.first).to eq(q1.id)
      get '/api/v1/questions', params: { sort: 'bogus; drop table' }, headers: headers
      expect(response).to have_http_status(:ok)
    end

    it 'is readable by teachers for their own subjects, but not by students' do
      teacher.teacher_subjects.create!(subject: q1.subject)
      get '/api/v1/questions', headers: auth_headers(teacher)
      expect(response).to have_http_status(:ok)
      expect(json[:data].find { |r| r[:id] == q1.id }[:can_edit]).to be(true)
      other = create(:question)
      get '/api/v1/questions', params: { ids: [other.id] }, headers: auth_headers(teacher)
      expect(json[:data]).to be_empty

      get '/api/v1/questions', headers: auth_headers(create(:user, :student))
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'GET /api/v1/questions/facets' do
    it 'counts by difficulty, answer type, status, target exam and the next taxonomy level' do
      get '/api/v1/questions/facets', params: { chapter_id: kingdom.id }, headers: headers
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data[:total]).to eq(3)
      expect(data[:difficulty]).to eq(easy: 1, medium: 1, hard: 1)
      expect(data[:answer_type]).to include(single: 2, multiple: 1, numerical: 0)
      expect(data[:status]).to include(draft: 1, ready: 2, archived: 0)
      expect(data[:target_exams]).to contain_exactly({ id: neet.id, name: 'NEET', count: 1 },
                                                     { id: jee.id, name: 'JEE Main', count: 1 })
      expect(data[:level]).to eq('topic')
      expect(data[:children]).to eq([
                                      { id: algae.id, name: 'Algae', count: 2, difficulty: { easy: 1, medium: 1, hard: 0 } },
                                      { id: fungi.id, name: 'Fungi', count: 1, difficulty: { easy: 0, medium: 0, hard: 1 } }
                                    ])
    end

    it 'shows chapters inside a filtered section and sections for a subject, and subjects without a filter' do
      get '/api/v1/questions/facets', params: { section_id: botany.id }, headers: headers
      expect(json[:data][:level]).to eq('chapter')
      expect(json[:data][:children].pluck(:name)).to eq(['Plant Kingdom'])
      expect(json[:data][:children].first[:count]).to eq(3)

      get '/api/v1/questions/facets', params: { subject_id: botany.subject_id }, headers: headers
      expect(json[:data][:level]).to eq('section')
      get '/api/v1/questions/facets', headers: headers
      expect(json[:data][:level]).to eq('subject')
    end

    it 'applies the same filters as the list' do
      get '/api/v1/questions/facets', params: { chapter_id: kingdom.id, difficulty: ['easy'], q: 'agar' }, headers: headers
      expect(json[:data][:total]).to eq(1)
      expect(json[:data][:children]).to eq([{ id: algae.id, name: 'Algae', count: 1, difficulty: { easy: 1, medium: 0, hard: 0 } }])
    end

    it 'is staff only' do
      get '/api/v1/questions/facets', headers: auth_headers(teacher)
      expect(response).to have_http_status(:ok)
      get '/api/v1/questions/facets', headers: auth_headers(create(:user, :student))
      expect(response).to have_http_status(:forbidden)
    end
  end
end
# rubocop:enable Layout/LineLength, RSpec/IndexedLet, RSpec/MultipleMemoizedHelpers
