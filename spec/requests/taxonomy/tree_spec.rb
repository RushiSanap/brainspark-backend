require 'rails_helper'

RSpec.describe 'GET /api/v1/taxonomy/tree', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:topic) { create(:topic) }

  before do
    create(:question, topic: topic, status: 'ready')
    create(:question, topic: topic, status: 'draft')
    create(:question, topic: topic, status: 'archived')
  end

  it 'returns the 4-level tree with question counts at every level' do
    get '/api/v1/taxonomy/tree', headers: auth_headers(admin)

    expect(response).to have_http_status(:ok)
    subject = json[:data].find { |s| s[:id] == topic.chapter.section.subject_id }
    expect(subject[:question_counts]).to include(total: 2, ready: 1, draft: 1, archived: 1)
    section = subject[:sections].find { |s| s[:id] == topic.chapter.section_id }
    chapter = section[:chapters].first
    expect(chapter[:question_counts]).to include(total: 2, ready: 1, draft: 1)
    expect(chapter[:topics].first).to include(id: topic.id, question_counts: include(total: 2))
    expect(chapter).not_to have_key(:grade_ids)
    expect(section[:grade_id]).to eq(topic.chapter.section.grade_id)
    expect(subject[:grade_ids]).to eq([topic.chapter.section.grade_id])
  end

  it 'includes the default General section of every class a subject is taught in' do
    class11 = create(:grade, level: 11)
    class12 = create(:grade, level: 12)
    physics = create(:subject, name: 'Physics')
    Taxonomy::Save.call(record: physics, attributes: {}, grade_ids: [class11.id, class12.id])
    get '/api/v1/taxonomy/tree', headers: auth_headers(admin)
    row = json[:data].find { |s| s[:name] == 'Physics' }
    expect(row[:grade_ids]).to eq([class11.id, class12.id])
    expect(row[:sections].map { |s| [s[:name], s[:grade_id], s[:is_default]] }).to eq([['General', class11.id, true], ['General', class12.id, true]])
  end

  it 'keeps only one class when grade_id is given: its subjects and its sections' do
    class11 = create(:grade, level: 11)
    class9 = create(:grade, level: 9)
    physics = create(:subject, name: 'Physics')
    history = create(:subject, name: 'History')
    Taxonomy::Save.call(record: physics, attributes: {}, grade_ids: [class11.id, class9.id])
    Taxonomy::Save.call(record: history, attributes: {}, grade_ids: [class9.id])
    get '/api/v1/taxonomy/tree', params: { grade_id: class9.id }, headers: auth_headers(admin)
    expect(json[:data].pluck(:name)).to include('Physics', 'History')
    expect(json[:data].flat_map { |s| s[:sections] }.pluck(:grade_id).uniq).to eq([class9.id])
    get '/api/v1/taxonomy/tree', params: { grade_id: class11.id }, headers: auth_headers(admin)
    expect(json[:data].pluck(:name)).not_to include('History')
    expect(json[:data].find { |s| s[:name] == 'Physics' }[:grade_ids]).to eq([class9.id, class11.id].sort_by { |id| Grade.find(id).level })
  end

  it 'hides archived items unless include_archived=true' do
    topic.update!(archived_at: Time.current)
    get '/api/v1/taxonomy/tree', headers: auth_headers(admin)
    chapter = json[:data].flat_map { |s| s[:sections] }.flat_map { |s| s[:chapters] }.first
    expect(chapter[:topics]).to eq([])

    get '/api/v1/taxonomy/tree', params: { include_archived: true }, headers: auth_headers(admin)
    chapter = json[:data].flat_map { |s| s[:sections] }.flat_map { |s| s[:chapters] }.first
    expect(chapter[:topics].first).to include(id: topic.id, archived: true)
  end

  it 'is readable by teachers and marks the subjects they may edit' do
    teacher.teacher_subjects.create!(subject: topic.chapter.section.subject)
    other = create(:subject)
    get '/api/v1/taxonomy/tree', headers: auth_headers(teacher)
    expect(response).to have_http_status(:ok)
    expect(json[:data].find { |s| s[:id] == topic.chapter.section.subject_id }[:can_edit_questions]).to be(true)
    expect(json[:data].find { |s| s[:id] == other.id }[:can_edit_questions]).to be(false)
  end

  it 'is forbidden for students and needs a token' do
    get '/api/v1/taxonomy/tree', headers: auth_headers(create(:user, :student))
    expect(response).to have_http_status(:forbidden)
    get '/api/v1/taxonomy/tree'
    expect(response).to have_http_status(:unauthorized)
  end
end
