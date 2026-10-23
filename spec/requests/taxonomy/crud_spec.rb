# rubocop:disable RSpec/NamedSubject
require 'rails_helper'

RSpec.describe 'Taxonomy CRUD', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:student) { create(:user, :student) }

  describe 'subjects' do
    let(:class11) { create(:grade, level: 11) }
    let(:class12) { create(:grade, level: 12) }

    it 'creates a subject taught in classes, each with a default General section' do
      post '/api/v1/subjects', params: { name: 'Biology', code: 'BIO', grade_ids: [class11.id, class12.id] }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(name: 'Biology', archived: false, grade_ids: [class11.id, class12.id])
      expect(json[:data]).not_to have_key(:code)
      sections = Subject.find(json[:data][:id]).sections
      expect(sections.map { |x| [x.name, x.grade_id, x.is_default] }).to contain_exactly(['General', class11.id, true], ['General', class12.id, true])
      expect(AuditLog.where(action: 'subject.created').count).to eq(1)
    end

    it 'rejects unknown classes and creates nothing' do
      post '/api/v1/subjects', params: { name: 'Biology', grade_ids: [0] }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('Unknown class ids')
      expect(Subject.where(name: 'Biology')).to be_empty
    end

    it 'links a class (with its General section) and unlinks an untouched one' do
      subject = create(:subject, name: 'Physics')
      patch "/api/v1/subjects/#{subject.id}", params: { grade_ids: [class11.id, class12.id] }, headers: auth_headers(admin)
      expect(json[:data][:grade_ids]).to eq([class11.id, class12.id])
      expect(Section.where(subject: subject, grade: class12).pluck(:name)).to eq(['General'])

      patch "/api/v1/subjects/#{subject.id}", params: { grade_ids: [class11.id] }, headers: auth_headers(admin)
      expect(json[:data][:grade_ids]).to eq([class11.id])
      expect(Section.where(subject: subject, grade: class12)).to be_empty
    end

    it 'leaves the classes alone when grade_ids is not sent' do
      subject = create(:subject)
      patch "/api/v1/subjects/#{subject.id}", params: { name: 'Renamed' }, headers: auth_headers(admin)
      expect(json[:data][:grade_ids]).to eq([class11.id])
    end

    it 'refuses to unlink a class that still has sections of its own (409)' do
      subject = create(:subject)
      create(:section, subject: subject, grade: class11, name: 'Mechanics')
      patch "/api/v1/subjects/#{subject.id}", params: { grade_ids: [] }, headers: auth_headers(admin)
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('Class 11 still has 1 section', 'Delete or archive them first')
      expect(subject.reload.grade_ids).to eq([class11.id])
    end

    it 'filters by class' do
      physics = create(:subject, name: 'Physics')
      history = create(:subject, name: 'History')
      patch "/api/v1/subjects/#{history.id}", params: { grade_ids: [create(:grade, level: 9).id] }, headers: auth_headers(admin)
      get '/api/v1/subjects', params: { grade_id: class11.id }, headers: auth_headers(teacher)
      expect(json[:data].pluck(:id)).to eq([physics.id])
      get '/api/v1/subjects', headers: auth_headers(teacher)
      expect(json[:data].find { |s| s[:id] == physics.id }[:grade_ids]).to eq([class11.id])
    end

    it 'copies a class syllabus to another class without touching questions, and can run again' do
      subject = create(:subject)
      patch "/api/v1/subjects/#{subject.id}", params: { grade_ids: [class11.id, class12.id] }, headers: auth_headers(admin)
      mechanics = create(:section, subject: subject, grade: class11, name: 'Mechanics')
      kinematics = create(:chapter, section: mechanics, name: 'Kinematics')
      create(:topic, chapter: kinematics, name: 'Projectile')
      post "/api/v1/subjects/#{subject.id}/copy_class", params: { from_grade_id: class11.id, to_grade_id: class12.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to eq(sections: 1, chapters: 1, topics: 1)
      copied = Section.find_by!(subject: subject, grade: class12, name: 'Mechanics')
      expect(copied.chapters.first.topics.pluck(:name)).to eq(['Projectile'])

      post "/api/v1/subjects/#{subject.id}/copy_class", params: { from_grade_id: class11.id, to_grade_id: class12.id }, headers: auth_headers(admin)
      expect(json[:data]).to eq(sections: 0, chapters: 0, topics: 0)
      post "/api/v1/subjects/#{subject.id}/copy_class", params: { from_grade_id: class11.id, to_grade_id: class11.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      post "/api/v1/subjects/#{subject.id}/copy_class", params: { from_grade_id: class11.id, to_grade_id: 0 }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      post "/api/v1/subjects/#{subject.id}/copy_class", params: { from_grade_id: class11.id, to_grade_id: class12.id }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end

    it 'validates the name' do
      post '/api/v1/subjects', params: { name: '' }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      expect(json[:errors].join).to match(/name/i)
    end

    it 'lists with question counts and hides archived by default' do
      create(:subject, name: 'Old', archived_at: Time.current)
      active = create(:subject, name: 'Chemistry')
      get '/api/v1/subjects', headers: auth_headers(teacher)
      expect(json[:data].pluck(:name)).to eq(['Chemistry'])
      expect(json[:data].first[:question_counts]).to eq(total: 0, ready: 0, draft: 0, needs_review: 0, archived: 0)

      get '/api/v1/subjects', params: { include_archived: true }, headers: auth_headers(admin)
      expect(json[:data].pluck(:name)).to contain_exactly('Old', active.name)
    end

    it 'updates, shows and audits' do
      subject = create(:subject)
      patch "/api/v1/subjects/#{subject.id}", params: { name: 'Renamed' }, headers: auth_headers(admin)
      expect(json[:data][:name]).to eq('Renamed')
      get "/api/v1/subjects/#{subject.id}", headers: auth_headers(teacher)
      expect(json[:data][:name]).to eq('Renamed')
      expect(AuditLog.where(action: 'subject.updated').count).to eq(1)
    end

    it 'deletes a fresh subject (its empty default sections and class links go with it)' do
      subject = create(:subject)
      delete "/api/v1/subjects/#{subject.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:no_content)
      expect(Subject.exists?(subject.id)).to be(false)
      expect(Section.where(subject_id: subject.id)).to be_empty
      expect(SubjectGrade.where(subject_id: subject.id)).to be_empty
    end

    it 'refuses to delete a subject that has chapters or questions (409, archive instead)' do
      chapter = create(:chapter)
      subject = chapter.section.subject
      delete "/api/v1/subjects/#{subject.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('Archive it instead')
      expect(Subject.exists?(subject.id)).to be(true)
    end

    it 'archives and unarchives' do
      subject = create(:subject)
      post "/api/v1/subjects/#{subject.id}/archive", headers: auth_headers(admin)
      expect(json[:data][:archived]).to be(true)
      post "/api/v1/subjects/#{subject.id}/unarchive", headers: auth_headers(admin)
      expect(json[:data][:archived]).to be(false)
      expect(AuditLog.where(action: %w[subject.archived subject.unarchived]).count).to eq(2)
    end

    it 'reorders' do
      a = create(:subject, name: 'A')
      b = create(:subject, name: 'B')
      c = create(:subject, name: 'C')
      post '/api/v1/subjects/reorder', params: { ids: [c.id, a.id, b.id] }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data].pluck(:id)).to eq([c.id, a.id, b.id])
      expect(json[:data].pluck(:position)).to eq([0, 1, 2])
    end

    it 'is admin-only for writes' do
      post '/api/v1/subjects', params: { name: 'X' }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      post '/api/v1/subjects', params: { name: 'X' }, headers: auth_headers(student)
      expect(response).to have_http_status(:forbidden)
      get '/api/v1/subjects', headers: auth_headers(student)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'sections' do
    subject { create(:subject) }

    let(:class11) { subject.grades.first }

    it 'creates under a class, filters by subject and class and puts new items last' do
      post '/api/v1/sections', params: { subject_id: subject.id, grade_id: class11.id, name: 'Botany' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(name: 'Botany', subject_id: subject.id, grade_id: class11.id, grade_name: 'Class 11', is_default: false, position: 1)

      get '/api/v1/sections', params: { subject_id: subject.id, grade_id: class11.id }, headers: auth_headers(teacher)
      expect(json[:data].pluck(:name)).to eq(%w[General Botany])
      get '/api/v1/sections', params: { subject_id: subject.id, grade_id: create(:grade, level: 5).id }, headers: auth_headers(teacher)
      expect(json[:data]).to be_empty
    end

    it 'needs a class the subject is taught in, and an active subject' do
      post '/api/v1/sections', params: { subject_id: subject.id, name: 'Botany' }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('Class is required')
      post '/api/v1/sections', params: { subject_id: subject.id, grade_id: create(:grade, level: 5).id, name: 'Botany' }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('not linked to', 'Link the class to the subject first')
      post '/api/v1/sections', params: { name: 'Botany' }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      subject.update!(archived_at: Time.current)
      post '/api/v1/sections', params: { subject_id: subject.id, grade_id: class11.id, name: 'Botany' }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('archived')
    end

    it 'allows the same name in different classes but not twice in one class' do
      class12 = create(:grade, level: 12)
      patch "/api/v1/subjects/#{subject.id}", params: { grade_ids: [class11.id, class12.id] }, headers: auth_headers(admin)
      post '/api/v1/sections', params: { subject_id: subject.id, grade_id: class11.id, name: 'General' }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      post '/api/v1/sections', params: { subject_id: subject.id, grade_id: class12.id, name: 'Mechanics' }, headers: auth_headers(admin)
      post '/api/v1/sections', params: { subject_id: subject.id, grade_id: class11.id, name: 'Mechanics' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
    end

    it 'does not move a section to another subject or class on update' do
      section = create(:section, subject: subject)
      other = create(:subject)
      patch "/api/v1/sections/#{section.id}", params: { name: 'New', subject_id: other.id, grade_id: other.grades.first.id }, headers: auth_headers(admin)
      expect(section.reload).to have_attributes(name: 'New', subject_id: subject.id, grade_id: class11.id)
    end

    it 'blocks delete when chapters exist and allows it when empty' do
      section = create(:section, subject: subject)
      create(:chapter, section: section)
      delete "/api/v1/sections/#{section.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:conflict)

      empty = create(:section, subject: subject)
      delete "/api/v1/sections/#{empty.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:no_content)
    end

    it 'reorders within one subject and class only' do
      a = create(:section, subject: subject)
      b = create(:section, subject: subject)
      post '/api/v1/sections/reorder', params: { ids: [b.id, a.id] }, headers: auth_headers(admin)
      expect(json[:data].pluck(:id).first(2)).to eq([b.id, a.id])

      foreign = create(:section)
      post '/api/v1/sections/reorder', params: { ids: [a.id, foreign.id] }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)

      class12 = create(:grade, level: 12)
      patch "/api/v1/subjects/#{subject.id}", params: { grade_ids: [class11.id, class12.id] }, headers: auth_headers(admin)
      other_class = create(:section, subject: subject, grade: class12)
      post '/api/v1/sections/reorder', params: { ids: [a.id, other_class.id] }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end

    it 'cannot unarchive under an archived subject' do
      section = create(:section, subject: subject, archived_at: Time.current)
      subject.update!(archived_at: Time.current)
      post "/api/v1/sections/#{section.id}/unarchive", headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end
  end

  describe 'chapters' do
    let(:section) { create(:section) }

    it 'creates and updates, with no class of its own (it follows its section)' do
      post '/api/v1/chapters', params: { section_id: section.id, name: 'Plant Kingdom', grade_ids: [1] }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(name: 'Plant Kingdom', section_id: section.id)
      expect(json[:data]).not_to have_key(:grade_ids)
      patch "/api/v1/chapters/#{json[:data][:id]}", params: { name: 'Plants' }, headers: auth_headers(admin)
      expect(json[:data]).to include(name: 'Plants')
    end

    it 'lists by section, subject or class' do
      chapter = create(:chapter, section: section)
      create(:chapter)
      get '/api/v1/chapters', params: { section_id: section.id }, headers: auth_headers(teacher)
      expect(json[:data].pluck(:id)).to eq([chapter.id])
      get '/api/v1/chapters', params: { subject_id: section.subject_id }, headers: auth_headers(teacher)
      expect(json[:data].pluck(:id)).to eq([chapter.id])
      get '/api/v1/chapters', params: { grade_id: section.grade_id }, headers: auth_headers(teacher)
      expect(json[:data].pluck(:id)).to include(chapter.id)
      get '/api/v1/chapters', params: { grade_id: create(:grade, level: 3).id }, headers: auth_headers(teacher)
      expect(json[:data]).to be_empty
    end

    it 'blocks delete when it has topics or questions, archives instead' do
      chapter = create(:chapter, section: section)
      topic = create(:topic, chapter: chapter)
      delete "/api/v1/chapters/#{chapter.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:conflict)
      create(:question, topic: topic)
      delete "/api/v1/topics/#{topic.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('1 question')
      post "/api/v1/chapters/#{chapter.id}/archive", headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'topics' do
    let(:chapter) { create(:chapter) }

    it 'creates, lists, updates and reorders' do
      post '/api/v1/topics', params: { chapter_id: chapter.id, name: 'Algae' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(name: 'Algae', chapter_id: chapter.id)
      a = json[:data][:id]
      post '/api/v1/topics', params: { chapter_id: chapter.id, name: 'Fungi' }, headers: auth_headers(admin)
      b = json[:data][:id]

      get '/api/v1/topics', params: { chapter_id: chapter.id }, headers: auth_headers(teacher)
      expect(json[:data].pluck(:id)).to eq([a, b])

      post '/api/v1/topics/reorder', params: { ids: [b, a] }, headers: auth_headers(admin)
      get '/api/v1/topics', params: { chapter_id: chapter.id }, headers: auth_headers(teacher)
      expect(json[:data].pluck(:id)).to eq([b, a])

      patch "/api/v1/topics/#{a}", params: { name: 'Algae and Lichens' }, headers: auth_headers(admin)
      expect(json[:data][:name]).to eq('Algae and Lichens')
    end

    it 'returns 404 for unknown ids and 403 for teachers writing' do
      get '/api/v1/topics/0', headers: auth_headers(admin)
      expect(response).to have_http_status(:not_found)
      post '/api/v1/topics', params: { chapter_id: chapter.id, name: 'x' }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end
  end
end
# rubocop:enable RSpec/NamedSubject
