require 'rails_helper'

# rubocop:disable RSpec/IndexedLet, RSpec/MultipleMemoizedHelpers, RSpec/ScatteredLet

# A teacher manages sections, chapters and topics only for the subjects they teach, in the classes of their batches.
RSpec.describe 'Taxonomy for teachers', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:class11) { create(:grade, level: 11) }
  let(:class12) { create(:grade, level: 12) }
  let(:physics) { create(:subject, name: 'Physics') }
  let(:chemistry) { create(:subject, name: 'Chemistry') }
  let!(:section) { create(:section, subject: physics, grade: class11, name: 'Mechanics') }
  let!(:chapter) { create(:chapter, section: section, name: 'Kinematics') }
  let!(:topic) { create(:topic, chapter: chapter, name: 'Projectile') }

  before do
    [physics, chemistry].each { |s| Taxonomy::Save.call(record: s, attributes: {}, grade_ids: [class11.id, class12.id]) }
    # teaches Physics, in Class 11 only
    teacher.teacher_subjects.create!(subject: physics)
    TeachingAssignment.create!(teacher: teacher, subject: physics, course: create(:course, grade: class11))
  end

  let(:headers) { auth_headers(teacher) }

  describe 'inside their subject and class' do
    it 'adds a section, a chapter and a topic' do
      post '/api/v1/sections', params: { subject_id: physics.id, grade_id: class11.id, name: 'Optics' }, headers: headers
      expect(response).to have_http_status(:created)
      new_section = json[:data][:id]
      post '/api/v1/chapters', params: { section_id: new_section, name: 'Lenses' }, headers: headers
      expect(response).to have_http_status(:created)
      post '/api/v1/topics', params: { chapter_id: json[:data][:id], name: 'Thin lens' }, headers: headers
      expect(response).to have_http_status(:created)
      expect(AuditLog.where(action: 'section.created', actor: teacher)).to exist
    end

    it 'renames, archives, unarchives, reorders and deletes' do
      patch "/api/v1/topics/#{topic.id}", params: { name: 'Projectile motion' }, headers: headers
      expect(json[:data][:name]).to eq('Projectile motion')
      post "/api/v1/chapters/#{chapter.id}/archive", headers: headers
      expect(response).to have_http_status(:ok)
      post "/api/v1/chapters/#{chapter.id}/unarchive", headers: headers
      expect(response).to have_http_status(:ok)
      other = create(:chapter, section: section, name: 'Dynamics')
      post '/api/v1/chapters/reorder', params: { ids: [other.id, chapter.id] }, headers: headers
      expect(response).to have_http_status(:ok)
      delete "/api/v1/topics/#{topic.id}", headers: headers
      expect(response).to have_http_status(:no_content)
    end

    it 'copies a syllabus into their class' do
      other_section = create(:section, subject: physics, grade: class12, name: 'Waves')
      create(:chapter, section: other_section, name: 'Sound')
      post "/api/v1/subjects/#{physics.id}/copy_class", params: { from_grade_id: class12.id, to_grade_id: class11.id }, headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(sections: 1, chapters: 1)
    end
  end

  describe 'outside it' do
    it 'refuses another subject, even in their class' do
      other = create(:section, subject: chemistry, grade: class11, name: 'Atoms')
      post '/api/v1/sections', params: { subject_id: chemistry.id, grade_id: class11.id, name: 'Bonds' }, headers: headers
      expect(response).to have_http_status(:forbidden)
      delete "/api/v1/sections/#{other.id}", headers: headers
      expect(response).to have_http_status(:forbidden)
      expect(Section.exists?(other.id)).to be(true)
    end

    it 'refuses another class of their own subject' do
      class12_section = create(:section, subject: physics, grade: class12, name: 'Waves')
      class12_chapter = create(:chapter, section: class12_section)
      post '/api/v1/sections', params: { subject_id: physics.id, grade_id: class12.id, name: 'Optics' }, headers: headers
      expect(response).to have_http_status(:forbidden)
      post '/api/v1/chapters', params: { section_id: class12_section.id, name: 'X' }, headers: headers
      expect(response).to have_http_status(:forbidden)
      post '/api/v1/topics', params: { chapter_id: class12_chapter.id, name: 'X' }, headers: headers
      expect(response).to have_http_status(:forbidden)
      patch "/api/v1/sections/#{class12_section.id}", params: { name: 'Renamed' }, headers: headers
      expect(response).to have_http_status(:forbidden)
      post "/api/v1/subjects/#{physics.id}/copy_class", params: { from_grade_id: class11.id, to_grade_id: class12.id }, headers: headers
      expect(response).to have_http_status(:forbidden)
    end

    it 'refuses a reorder that includes anything out of scope' do
      mine = create(:chapter, section: section)
      theirs = create(:chapter, section: create(:section, subject: chemistry, grade: class11))
      post '/api/v1/chapters/reorder', params: { ids: [mine.id, theirs.id] }, headers: headers
      expect(response).to have_http_status(:forbidden)
    end

    it 'keeps subjects, their classes and target exams admin only' do
      post '/api/v1/subjects', params: { name: 'Art', grade_ids: [class11.id] }, headers: headers
      expect(response).to have_http_status(:forbidden)
      patch "/api/v1/subjects/#{physics.id}", params: { name: 'Physics 2', grade_ids: [class11.id] }, headers: headers
      expect(response).to have_http_status(:forbidden)
      delete "/api/v1/subjects/#{physics.id}", headers: headers
      expect(response).to have_http_status(:forbidden)
      post "/api/v1/subjects/#{physics.id}/archive", headers: headers
      expect(response).to have_http_status(:forbidden)
      post '/api/v1/subjects/reorder', params: { ids: [physics.id] }, headers: headers
      expect(response).to have_http_status(:forbidden)
      post '/api/v1/target_exams', params: { name: 'NEET' }, headers: headers
      expect(response).to have_http_status(:forbidden)
    end

    it 'gives a teacher without batches, and students, nothing to manage' do
      no_batches = create(:user, :teacher)
      no_batches.teacher_subjects.create!(subject: physics)
      post '/api/v1/sections', params: { subject_id: physics.id, grade_id: class11.id, name: 'Optics' }, headers: auth_headers(no_batches)
      expect(response).to have_http_status(:forbidden)
      post '/api/v1/sections', params: { subject_id: physics.id, grade_id: class11.id, name: 'Optics' }, headers: auth_headers(create(:user, :student))
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'GET /api/v1/taxonomy/tree' do
    it 'tells each viewer which classes of a subject they may set up' do
      get '/api/v1/taxonomy/tree', headers: headers
      rows = json[:data].index_by { |s| s[:name] }
      expect(rows['Physics'][:manageable_grade_ids]).to eq([class11.id])
      expect(rows['Chemistry'][:manageable_grade_ids]).to eq([])
      get '/api/v1/taxonomy/tree', headers: auth_headers(admin)
      expect(json[:data].find { |s| s[:name] == 'Physics' }[:manageable_grade_ids]).to eq([class11.id, class12.id])
    end
  end
end

# rubocop:enable RSpec/IndexedLet, RSpec/MultipleMemoizedHelpers, RSpec/ScatteredLet
