# rubocop:disable RSpec/MultipleMemoizedHelpers, Layout/LineLength
require 'rails_helper'

RSpec.describe 'Exam class and scope', type: :request do
  include ExamBuilderHelpers

  let(:admin) { create(:user, :admin) }
  let(:headers) { auth_headers(admin) }
  let(:grade) { Grade.find_by(level: 11) || create(:grade, level: 11) }
  let(:other_grade) { Grade.find_by(level: 12) || create(:grade, level: 12) }
  let(:subject_record) { create(:subject, name: 'Physics') }
  let(:section) { create(:section, name: 'Mechanics', subject: subject_record, grade: grade) }
  let(:chapter) { create(:chapter, name: 'Laws of Motion', section: section) }
  let(:topic) { create(:topic, name: 'Friction', chapter: chapter) }
  let(:other_chapter) { create(:chapter, name: 'Kinematics', section: section) }
  let(:other_topic) { create(:topic, name: 'Projectile', chapter: other_chapter) }

  def create_exam(**attrs)
    post '/api/v1/exams', params: { title: 'Test', category: 'chapter_test', total_questions: 10, total_marks: 40, marks_per_question: 4 }.merge(attrs), headers: headers, as: :json
  end

  before { SubjectGrade.find_or_create_by!(subject: subject_record, grade: grade) }

  it 'creates a chapter test with its class and the path down to the chapter, and returns them' do
    create_exam(grade_ids: [grade.id], scope_subject_id: subject_record.id, scope_section_id: section.id, scope_chapter_id: chapter.id, scope_topic_id: topic.id)
    expect(response).to have_http_status(:created)
    expect(json[:data]).to include(category: 'chapter_test', grade_ids: [grade.id])
    # a chapter test goes down to the chapter only: the topic is cleared
    expect(json[:data][:scope]).to eq(subject_id: subject_record.id, section_id: section.id, chapter_id: chapter.id, topic_id: nil)
  end

  it 'knows the section test, which needs class, subject and section' do
    create_exam(category: 'section_test', grade_ids: [grade.id], scope_subject_id: subject_record.id)
    expect(response).to have_http_status(:unprocessable_content)
    expect(json[:errors]).to include('Choose the section.')
    create_exam(category: 'section_test', grade_ids: [grade.id], scope_subject_id: subject_record.id, scope_section_id: section.id)
    expect(response).to have_http_status(:created)
    expect(json[:data][:scope]).to include(section_id: section.id, chapter_id: nil)
  end

  it 'asks for every level down to the category and for exactly one class' do
    create_exam(grade_ids: [grade.id], scope_subject_id: subject_record.id)
    expect(json[:errors]).to include('Choose the section.', 'Choose the chapter.')
    create_exam(grade_ids: [grade.id, other_grade.id], scope_subject_id: subject_record.id, scope_section_id: section.id, scope_chapter_id: chapter.id)
    expect(json[:errors]).to include('Choose exactly one class for this kind of test.')
    create_exam(scope_subject_id: subject_record.id, scope_section_id: section.id, scope_chapter_id: chapter.id)
    expect(json[:errors]).to include('Choose a class.')
  end

  it 'refuses nodes that do not belong together' do
    create_exam(grade_ids: [other_grade.id], scope_subject_id: subject_record.id, scope_section_id: section.id, scope_chapter_id: chapter.id)
    expect(json[:errors].join(' ')).to include('Physics is not taught in that class')
    create_exam(grade_ids: [grade.id], scope_subject_id: subject_record.id, scope_section_id: section.id, scope_chapter_id: create(:chapter).id)
    expect(json[:errors]).to include('That chapter is not in this section.')
    chapter.update!(archived_at: Time.current)
    create_exam(grade_ids: [grade.id], scope_subject_id: subject_record.id, scope_section_id: section.id, scope_chapter_id: chapter.id)
    expect(json[:errors].join(' ')).to include('Laws of Motion is archived')
  end

  it 'takes one or more classes and no scope for a full mock or custom exam' do
    create_exam(category: 'full_mock', grade_ids: [grade.id, other_grade.id], scope_subject_id: subject_record.id)
    expect(response).to have_http_status(:created)
    expect(json[:data]).to include(grade_ids: [grade.id, other_grade.id].sort)
    expect(json[:data][:scope]).to eq(subject_id: nil, section_id: nil, chapter_id: nil, topic_id: nil)
    create_exam(category: 'custom', grade_ids: [grade.id], scope_subject_id: subject_record.id)
    expect(json[:data][:scope]).to eq(subject_id: nil, section_id: nil, chapter_id: nil, topic_id: nil) # a custom exam has no scope
  end

  it 'still accepts an exam with neither class nor scope (older exams and API clients)' do
    create_exam(category: 'topic_test')
    expect(response).to have_http_status(:created)
    expect(json[:data]).to include(grade_ids: [])
    patch "/api/v1/exams/#{json[:data][:id]}", params: { title: 'Renamed' }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
  end

  describe 'questions inside the scope only' do
    let(:inside) { create(:question, :ready, topic: topic) }
    let(:outside) { create(:question, :ready, topic: other_topic) }
    let(:exam_id) do
      create_exam(grade_ids: [grade.id], scope_subject_id: subject_record.id, scope_section_id: section.id, scope_chapter_id: chapter.id,
                  parts: [{ name: 'Physics', subject_id: subject_record.id, question_count: 10 }])
      json[:data][:id]
    end
    let(:part_id) { Exam.find(exam_id).parts.first.id }

    it 'refuses a question of another chapter and takes one of the chapter' do
      post "/api/v1/exams/#{exam_id}/questions", params: { part_id: part_id, question_ids: [outside.id] }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].join(' ')).to include("outside this exam's class or scope")
      post "/api/v1/exams/#{exam_id}/questions", params: { part_id: part_id, question_ids: [inside.id] }, headers: headers, as: :json
      expect(response).to have_http_status(:created).or have_http_status(:ok)
    end

    it 'limits the random picks to the scope' do
      exam = Exam.find(exam_id)
      inside
      outside
      pool = Exams::Selection::Pool.new(exam: exam, spec: { scope: { level: 'subject', ids: [subject_record.id] }, filters: { exclude_question_ids: [], target_exam_ids: [], sources: [], tags: [], exclude_tags: [], grade_ids: [] } })
      expect(pool.relation.pluck(:id)).to eq([inside.id])
    end

    it 'checks the paper for strays, and asks before a new scope drops questions' do
      exam = Exam.find(exam_id)
      post "/api/v1/exams/#{exam_id}/questions", params: { part_id: part_id, question_ids: [inside.id] }, headers: headers, as: :json
      stray = ExamQuestion.create!(exam: exam, exam_part: exam.parts.first, question: outside, question_version: outside.current_version, position: 5)
      get "/api/v1/exams/#{exam_id}/validation", headers: headers
      check = json[:data][:checks].find { |c| c[:key] == 'in_scope' }
      expect(check).to include(ok: false)
      expect(check[:message]).to include("##{outside.id}")
      stray.destroy

      patch "/api/v1/exams/#{exam_id}", params: { scope_chapter_id: other_chapter.id }, headers: headers, as: :json
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('1 question in this exam is outside the new class or scope')
      expect(ExamQuestion.where(exam_id: exam_id).count).to eq(1)

      patch "/api/v1/exams/#{exam_id}", params: { scope_chapter_id: other_chapter.id, remove_outside_scope: true }, headers: headers, as: :json
      expect(response).to have_http_status(:ok)
      expect(ExamQuestion.where(exam_id: exam_id).count).to eq(0)
      expect(json[:data][:scope][:chapter_id]).to eq(other_chapter.id)
    end
  end

  it 'refuses to replace a question with one outside the scope' do
    create_exam(grade_ids: [grade.id], scope_subject_id: subject_record.id, scope_section_id: section.id, scope_chapter_id: chapter.id,
                parts: [{ name: 'Physics', subject_id: subject_record.id, question_count: 10 }])
    exam = Exam.find(json[:data][:id])
    first = create(:question, :ready, topic: topic)
    stray = create(:question, :ready, topic: other_topic)
    item = ExamQuestion.create!(exam: exam, exam_part: exam.parts.first, question: first, question_version: first.current_version, position: 1)
    post "/api/v1/exams/#{exam.id}/questions/#{item.id}/replace", params: { mode: 'manual', question_id: stray.id }, headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(json[:errors].join(' ')).to include("outside this exam's class or scope")
  end

  it 'copies the classes when an exam is cloned' do
    create_exam(grade_ids: [grade.id], scope_subject_id: subject_record.id, scope_section_id: section.id, scope_chapter_id: chapter.id)
    post "/api/v1/exams/#{json[:data][:id]}/clone", headers: headers, as: :json
    expect(json[:data]).to include(grade_ids: [grade.id])
    expect(json[:data][:scope]).to include(chapter_id: chapter.id)
  end
end
# rubocop:enable RSpec/MultipleMemoizedHelpers, Layout/LineLength
