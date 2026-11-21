require 'rails_helper'

# rubocop:disable RSpec/IndexedLet, RSpec/MultipleMemoizedHelpers

RSpec.describe 'Organisation structure', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:teacher_user) }
  let(:student) { create(:student_user) }
  let(:class11) { create(:grade, level: 11) }
  let(:class9) { create(:grade, level: 9) }

  describe 'GET /api/v1/grades' do
    before { [class9, class11] }

    it 'lists grades for every role', doc: 'grades_index' do
      [admin, teacher, student].each do |user|
        get '/api/v1/grades', headers: auth_headers(user)
        expect(response).to have_http_status(:ok)
        expect(json[:data].pluck(:level)).to include(9, 11)
        expect(json[:data].pluck(:level)).to eq(json[:data].pluck(:level).sort)
      end
      expect(json[:data].find { |g| g[:level] == 9 }).to eq(id: class9.id, level: 9, name: 'Class 9')
    end

    it 'requires sign in' do
      get '/api/v1/grades'
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'locations' do
    let!(:pune) { create(:location, name: 'Pune', city: 'Pune') }

    it 'lists locations with counts for staff', doc: 'locations_index' do
      course = create(:course, location: pune, grade: class9)
      create(:batch, course: course)
      get '/api/v1/locations', headers: auth_headers(teacher)
      expect(response).to have_http_status(:ok)
      expect(json[:data].first).to include(name: 'Pune', active: true, class_count: 1, batch_count: 1, grade_ids: [class9.id], class_grade_ids: [class9.id])
    end

    it 'filters by active and q' do
      create(:location, name: 'Nashik', active: false)
      get '/api/v1/locations', params: { active: 'false', q: 'nash' }, headers: auth_headers(admin)
      expect(json[:data].pluck(:name)).to eq(['Nashik'])
    end

    it 'denies students' do
      get '/api/v1/locations', headers: auth_headers(student)
      expect(response).to have_http_status(:forbidden)
    end

    it 'creates a location and audits it (admin)', doc: 'locations_create' do
      post '/api/v1/locations', params: { name: 'Mumbai', code: 'MUM', city: 'Mumbai' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(AuditLog.where(action: 'locations.create', auditable_id: json[:data][:id], actor: admin)).to exist
    end

    it 'updates a location (admin)', doc: 'locations_update' do
      id = pune.id
      patch "/api/v1/locations/#{id}", params: { active: false }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data][:active]).to be(false)
      expect(AuditLog.find_by(action: 'locations.update').changeset).to include('active' => [true, false])
    end

    it 'rejects duplicate names (case-insensitive) and blanks' do
      post '/api/v1/locations', params: { name: 'PUNE' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      post '/api/v1/locations', params: { name: '' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors]).to include("Name can't be blank")
    end

    it 'denies teachers from writing' do
      post '/api/v1/locations', params: { name: 'X' }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      delete "/api/v1/locations/#{pune.id}", headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end

    it 'deletes an unused location' do
      delete "/api/v1/locations/#{pune.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:no_content)
      expect(Location.exists?(pune.id)).to be(false)
      expect(AuditLog.where(action: 'locations.delete')).to exist
    end

    it 'refuses to delete a location in use with 409', doc: 'locations_delete_conflict' do
      create(:batch, course: create(:course, location: pune, grade: class9))
      delete "/api/v1/locations/#{pune.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('in use', '1 class with batches or students', 'Deactivate')
      expect(Location.exists?(pune.id)).to be(true)
    end

    it 'offers classes when creating a location, without setting any of them up yet', doc: 'locations_create_with_classes' do
      class10 = create(:grade, level: 10)
      post '/api/v1/locations', params: { name: 'Dodi', grade_ids: [class9.id, class10.id] }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(class_count: 0, grade_ids: [class9.id, class10.id], class_grade_ids: [], batch_count: 0)
      expect(json[:data][:grades].pluck(:level)).to eq([9, 10])
      expect(Course.where(location_id: json[:data][:id])).to be_empty
      expect(AuditLog.find_by(action: 'locations.create', auditable_id: json[:data][:id]).changeset).to include('grade_ids' => [[], [class9.id, class10.id].sort])
    end

    it 'changes the offered classes on update, and leaves them alone when grade_ids is omitted' do
      create(:course, location: pune, grade: class9)
      patch "/api/v1/locations/#{pune.id}", params: { city: 'Pune City' }, headers: auth_headers(admin)
      expect(json[:data][:grade_ids]).to eq([class9.id])
      patch "/api/v1/locations/#{pune.id}", params: { grade_ids: [class11.id] }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data][:grade_ids]).to eq([class11.id])
      # Class 9 had no batches or students, so it went with its offer; Class 11 is offered but not set up
      expect(Course.where(location: pune)).to be_empty
      expect(json[:data]).to include(class_count: 0, class_grade_ids: [])
      patch "/api/v1/locations/#{pune.id}", params: { grade_ids: [] }, headers: auth_headers(admin)
      expect(json[:data]).to include(class_count: 0, grade_ids: [])
    end

    it 'shows which offered classes are already set up, and keeps a set-up class on the offered list' do
      post '/api/v1/classes', params: { location_id: pune.id, grade_id: class9.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      get "/api/v1/locations/#{pune.id}", headers: auth_headers(admin)
      expect(json[:data]).to include(grade_ids: [class9.id], class_grade_ids: [class9.id])
      patch "/api/v1/locations/#{pune.id}", params: { grade_ids: [class9.id, class11.id] }, headers: auth_headers(admin)
      expect(json[:data]).to include(grade_ids: [class9.id, class11.id], class_grade_ids: [class9.id], class_count: 1)
    end

    it 'refuses to unlink a class that has batches or students' do
      create(:batch, course: create(:course, location: pune, grade: class9))
      patch "/api/v1/locations/#{pune.id}", params: { grade_ids: [class11.id] }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('Class 9 at Pune is in use', '1 batch')
      expect(Course.where(location: pune).pluck(:grade_id)).to eq([class9.id])
    end

    it 'rejects unknown classes' do
      post '/api/v1/locations', params: { name: 'Nowhere', grade_ids: [0] }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(Location.where(name: 'Nowhere')).to be_empty
    end

    it 'deletes a location whose classes are all empty, together with them' do
      course = Organisation::SaveCourse.call(attrs: { location_id: pune.id, grade_id: class9.id, has_batches: false }).course
      delete "/api/v1/locations/#{pune.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:no_content)
      expect(Course.exists?(course.id)).to be(false)
    end

    it 'returns 404 for a missing location' do
      get '/api/v1/locations/0', headers: auth_headers(admin)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'classes' do
    let(:pune) { create(:location, name: 'Pune') }
    let!(:physics) { create(:subject, name: 'Physics') }
    let!(:maths) { create(:subject, name: 'Maths') }

    it 'creates a class without batches, with its own subjects and a hidden default batch', doc: 'classes_create' do
      post '/api/v1/classes', params: { location_id: pune.id, grade_id: class9.id, has_batches: false, subject_ids: [physics.id, maths.id] },
                              headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(name: 'Class 9', has_batches: false, has_batch_types: false, batch_types: [], batch_count: 0,
                                     subject_ids: contain_exactly(physics.id, maths.id), batches: [])
      expect(json[:data][:grade]).to include(level: 9)
      expect(json[:data][:location]).to eq(id: pune.id, name: 'Pune')
      default = Batch.find(json[:data][:default_batch_id])
      expect(default).to have_attributes(default_batch: true, batch_type: 'standard')
      expect(default.subjects).to contain_exactly(physics, maths)
      expect(AuditLog.where(action: 'courses.create')).to exist
    end

    it 'creates a class with batches split into types' do
      post '/api/v1/classes', params: { location_id: pune.id, grade_id: class11.id, has_batches: true, has_batch_types: true,
                                        batch_types: ['Regular', 'Crash course'], batch_names: %w[PCM PCB] }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(has_batches: true, has_batch_types: true, batch_types: %w[regular crash_course], batch_names: %w[PCM PCB], default_batch_id: nil)
    end

    it 'starts a class without batches unless the request says otherwise' do
      post '/api/v1/classes', params: { location_id: pune.id, grade_id: class11.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(has_batches: false, batch_names: [])
    end

    it 'asks for at least one batch when batches are on, and trims and de-duplicates the names' do
      post '/api/v1/classes', params: { location_id: pune.id, grade_id: class11.id, has_batches: true }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('Choose at least one batch', 'Class 11 at Pune')
      post '/api/v1/classes', params: { location_id: pune.id, grade_id: class11.id, has_batches: true, batch_names: ['  PCM ', 'pcm', 'PCB', ''] },
                              headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data][:batch_names]).to eq(%w[PCM PCB])
    end

    it 'forgets the batch names when batches are turned off' do
      course = Organisation::SaveCourse.call(attrs: { location_id: pune.id, grade_id: class11.id, has_batches: true, batch_names: %w[PCM] }).course
      patch "/api/v1/classes/#{course.id}", params: { has_batches: false }, headers: auth_headers(admin)
      expect(json[:data]).to include(has_batches: false, batch_names: [])
    end

    it 'refuses to remove a batch name that a batch still has' do
      course = Organisation::SaveCourse.call(attrs: { location_id: pune.id, grade_id: class11.id, has_batches: true, batch_names: %w[PCM PCB] }).course
      create(:batch, course: course, name: 'PCM')
      patch "/api/v1/classes/#{course.id}", params: { has_batches: true, batch_names: %w[PCB] }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('still has batches named PCM')
      patch "/api/v1/classes/#{course.id}", params: { batch_names: %w[PCM PCB PCMB] }, headers: auth_headers(admin)
      expect(json[:data][:batch_names]).to eq(%w[PCM PCB PCMB])
    end

    it 'rejects unknown subjects, a duplicate class and missing fields' do
      post '/api/v1/classes', params: { location_id: pune.id, grade_id: class11.id, has_batches: false, subject_ids: [0] },
                              headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('Unknown subject ids')
      create(:course, location: pune, grade: class11)
      post '/api/v1/classes', params: { location_id: pune.id, grade_id: class11.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('already offered')
      post '/api/v1/classes', params: { name: 'JEE' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'does not allow batch types without batches' do
      post '/api/v1/classes', params: { location_id: pune.id, grade_id: class9.id, has_batches: false, has_batch_types: true, batch_types: ['regular'] },
                              headers: auth_headers(admin)
      expect(json[:data]).to include(has_batch_types: false, batch_types: [])
    end

    it 'lists classes with nested batches and student counts', doc: 'classes_index' do
      a = create(:course, location: pune, grade: class11, has_batch_types: true, batch_types: ['regular'])
      batch = create(:batch, course: a, name: 'PCM', batch_type: 'regular')
      batch.subjects << physics
      create(:student_user, batch: batch)
      create(:course, location: create(:location), grade: class9)
      get '/api/v1/classes', headers: auth_headers(admin)
      row = json[:data].find { |c| c[:id] == a.id }
      expect(row).to include(student_count: 1, batch_count: 1, subject_ids: [physics.id])
      expect(row[:batches]).to contain_exactly(include(id: batch.id, name: 'PCM', batch_type: 'regular', student_count: 1, subject_ids: [physics.id]))
      # a teacher sees only the classes (and batches) they teach; this teacher teaches none of them
      get '/api/v1/classes', params: { location_id: pune.id, grade_id: class11.id }, headers: auth_headers(teacher)
      expect(json[:data].pluck(:id)).to eq([])
      get '/api/v1/classes', headers: auth_headers(student)
      expect(response).to have_http_status(:forbidden)
    end

    it 'shows one class to an admin, and forbids a teacher a class they do not teach' do
      course = create(:course, location: pune, grade: class11)
      get "/api/v1/classes/#{course.id}", headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      get "/api/v1/classes/#{course.id}", headers: auth_headers(admin)
      expect(json[:data]).to include(id: course.id, has_batches: true)
    end

    it 'does not allow moving a class that has batches' do
      course = create(:course, location: pune, grade: class11)
      create(:batch, course: course)
      patch "/api/v1/classes/#{course.id}", params: { grade_id: class9.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'returns 409 when deleting a class with batches and deletes an empty one, default batch included' do
      course = create(:course, location: pune, grade: class11)
      batch = create(:batch, course: course)
      delete "/api/v1/classes/#{course.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('Class 11 at Pune cannot be deleted because it still has 1 batch', 'Delete the batches first')
      batch.destroy!
      delete "/api/v1/classes/#{course.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:no_content)

      plain = Organisation::SaveCourse.call(attrs: { location_id: pune.id, grade_id: class9.id, has_batches: false }).course
      delete "/api/v1/classes/#{plain.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:no_content)
      expect(Batch.where(course_id: plain.id)).to be_empty
    end

    it 'refuses to delete a class without batches while its students are still in it' do
      plain = Organisation::SaveCourse.call(attrs: { location_id: pune.id, grade_id: class9.id, has_batches: false }).course
      create(:student_user, batch: plain.default_batch)
      delete "/api/v1/classes/#{plain.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('Class 9 at Pune cannot be deleted because it still has 1 student', 'another class first')
    end

    it 'denies teachers from writing' do
      post '/api/v1/classes', params: { location_id: pune.id, grade_id: class11.id }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end

    describe 'class settings' do
      let(:course) { create(:course, location: pune, grade: class11, has_batch_types: true, batch_types: %w[regular integrated]) }

      it 'refuses to turn batches off while batches exist' do
        create(:batch, course: course, name: 'PCM', batch_type: 'regular')
        patch "/api/v1/classes/#{course.id}", params: { has_batches: false }, headers: auth_headers(admin)
        expect(response).to have_http_status(:unprocessable_content)
        expect(json[:errors].first).to include('still has 1 batch', 'Class 11 at Pune')
      end

      it 'turns batches off for an empty class and creates the hidden default batch' do
        patch "/api/v1/classes/#{course.id}", params: { has_batches: false, subject_ids: [physics.id] }, headers: auth_headers(admin)
        expect(response).to have_http_status(:ok)
        expect(json[:data]).to include(has_batches: false, has_batch_types: false, batch_types: [], subject_ids: [physics.id])
        expect(Batch.find(json[:data][:default_batch_id]).subjects).to eq([physics])
      end

      it 'turns batches on again: an empty hidden batch disappears, one with students becomes an ordinary batch' do
        plain = Organisation::SaveCourse.call(attrs: { location_id: pune.id, grade_id: class9.id, has_batches: false }).course
        patch "/api/v1/classes/#{plain.id}", params: { has_batches: true, batch_names: ['PCM'] }, headers: auth_headers(admin)
        expect(json[:data]).to include(has_batches: true, default_batch_id: nil, batches: [])

        other = Organisation::SaveCourse.call(attrs: { location_id: create(:location).id, grade_id: class9.id, has_batches: false }).course
        create(:student_user, batch: other.default_batch)
        patch "/api/v1/classes/#{other.id}", params: { has_batches: true, batch_names: ['PCM'] }, headers: auth_headers(admin)
        expect(json[:data][:default_batch_id]).to be_nil
        expect(json[:data][:batch_names]).to contain_exactly('PCM', 'All students')
        expect(json[:data][:batches]).to contain_exactly(include(name: 'All students', student_count: 1))
      end

      it 'refuses to remove a type that batches still use' do
        create(:batch, course: course, name: 'PCM', batch_type: 'integrated')
        patch "/api/v1/classes/#{course.id}", params: { batch_types: ['regular'] }, headers: auth_headers(admin)
        expect(response).to have_http_status(:unprocessable_content)
        expect(json[:errors].first).to include('Integrated')
        patch "/api/v1/classes/#{course.id}", params: { has_batch_types: false }, headers: auth_headers(admin)
        expect(response).to have_http_status(:unprocessable_content)
      end

      it 'allows adding a type and turning types off when no batch uses them' do
        patch "/api/v1/classes/#{course.id}", params: { batch_types: %w[regular integrated crash] }, headers: auth_headers(admin)
        expect(json[:data][:batch_types]).to eq(%w[regular integrated crash])
        patch "/api/v1/classes/#{course.id}", params: { has_batch_types: false }, headers: auth_headers(admin)
        expect(json[:data]).to include(has_batch_types: false, batch_types: [])
      end
    end
  end

  describe 'batches' do
    let(:pune) { create(:location, name: 'Pune') }
    let(:course11) { create(:course, location: pune, grade: class11, batch_names: %w[PCM A B Renamed]) }
    let(:course9) { create(:course, location: pune, grade: class9, batch_names: %w[Dup B Renamed]) }

    it 'creates a batch of a type the class offers, with subjects', doc: 'batches_create' do
      course11.update!(has_batch_types: true, batch_types: ['regular'])
      physics = create(:subject, name: 'Physics')
      post '/api/v1/batches', params: { course_id: course11.id, name: 'PCM', batch_type: 'Regular', academic_year: '2026-27', subject_ids: [physics.id] },
                              headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(name: 'PCM', batch_type: 'regular', student_count: 0, active: true, default_batch: false, subject_ids: [physics.id])
      expect(json[:data][:course]).to include(id: course11.id, has_batches: true, has_batch_types: true)
      expect(json[:data][:grade]).to include(level: 11)
      expect(AuditLog.where(action: 'batches.create')).to exist
    end

    it 'only accepts a name the class offers, saved the way the class spells it' do
      course = create(:course, location: pune, grade: class11, batch_names: %w[PCM PCB])
      post '/api/v1/batches', params: { course_id: course.id, name: 'Commerce', academic_year: '2026-27' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include("'Commerce' is not one of the batches", 'PCM and PCB', 'class settings')
      post '/api/v1/batches', params: { course_id: course.id, name: ' pcb ', academic_year: '2026-27' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data][:name]).to eq('PCB')
    end

    it 'asks to add batch names first when the class lists none' do
      course = create(:course, location: pune, grade: class11)
      post '/api/v1/batches', params: { course_id: course.id, name: 'PCM', academic_year: '2026-27' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('has no batch names yet')
    end

    it 'lets an existing batch keep a name the class does not list, until the name is changed' do
      batch = create(:batch, course: course11, name: 'Legacy name')
      patch "/api/v1/batches/#{batch.id}", params: { active: false }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      patch "/api/v1/batches/#{batch.id}", params: { name: 'Elsewhere' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'allows the same batch name under different types' do
      course11.update!(has_batch_types: true, batch_types: %w[regular integrated])
      create(:batch, course: course11, name: 'PCM', batch_type: 'regular', academic_year: '2026-27')
      post '/api/v1/batches', params: { course_id: course11.id, name: 'PCM', batch_type: 'integrated', academic_year: '2026-27' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
    end

    it 'replaces batch subjects on update and leaves them alone when omitted' do
      physics = create(:subject, name: 'Physics')
      maths = create(:subject, name: 'Maths')
      batch = create(:batch, course: course11)
      batch.subjects << physics
      patch "/api/v1/batches/#{batch.id}", params: { name: 'Renamed' }, headers: auth_headers(admin)
      expect(json[:data][:subject_ids]).to eq([physics.id])
      patch "/api/v1/batches/#{batch.id}", params: { subject_ids: [maths.id] }, headers: auth_headers(admin)
      expect(json[:data][:subjects]).to eq([{ id: maths.id, name: 'Maths' }])
    end

    it 'returns 409 for a duplicate batch name in the same course, type and year' do
      create(:batch, course: course9, name: 'Dup', academic_year: '2026-27')
      post '/api/v1/batches', params: { course_id: course9.id, name: 'Dup', academic_year: '2026-27' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:conflict)
    end

    it 'rejects a type the class does not offer, with a hint' do
      post '/api/v1/batches', params: { course_id: course9.id, name: 'B', batch_type: 'regular', academic_year: '2026-27' },
                              headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('turn on batch types')
      course11.update!(has_batch_types: true, batch_types: ['regular'])
      post '/api/v1/batches', params: { course_id: course11.id, name: 'B', batch_type: 'integrated', academic_year: '2026-27' },
                              headers: auth_headers(admin)
      expect(json[:errors].first).to include('must be one of Regular')
      post '/api/v1/batches', params: { course_id: course11.id, name: 'B', batch_type: 'bad type!', academic_year: '2026-27' },
                              headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'rejects batches in a class without batches and protects the hidden default batch' do
      plain = Organisation::SaveCourse.call(attrs: { location_id: pune.id, grade_id: create(:grade, level: 10).id, has_batches: false }).course
      post '/api/v1/batches', params: { course_id: plain.id, name: 'X', academic_year: '2026-27' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('has no batches')
      patch "/api/v1/batches/#{plain.default_batch.id}", params: { name: 'Hacked' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      delete "/api/v1/batches/#{plain.default_batch.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'can leave out the hidden default batches from the list' do
      plain = Organisation::SaveCourse.call(attrs: { location_id: pune.id, grade_id: create(:grade, level: 10).id, has_batches: false }).course
      named = create(:batch, course: course9)
      get '/api/v1/batches', params: { default_batch: 'false' }, headers: auth_headers(admin)
      expect(json[:data].pluck(:id)).to eq([named.id])
      get '/api/v1/batches', headers: auth_headers(admin)
      expect(json[:data].pluck(:id)).to include(plain.default_batch.id)
      expect(json[:data].find { |r| r[:id] == plain.default_batch.id }).to include(default_batch: true)
    end

    it 'lists rows with student counts', doc: 'batches_index' do
      a = create(:batch, course: course11, name: 'A', batch_type: 'integrated', academic_year: '2026-27')
      create(:student_user, batch: a)
      create(:student_user, batch: a).update!(active: false)
      get '/api/v1/batches', params: { location_id: pune.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      row = json[:data].find { |r| r[:id] == a.id }
      expect(row).to include(student_count: 1, batch_type: 'integrated')
    end

    it 'filters and paginates' do
      a = create(:batch, course: course11, name: 'A', batch_type: 'integrated', academic_year: '2026-27')
      b = create(:batch, course: course9, name: 'B', academic_year: '2025-26', active: false)
      get '/api/v1/batches', headers: auth_headers(admin)
      expect(json[:meta]).to include(page: 1, total: 2)
      expect(json[:data].find { |r| r[:id] == a.id }[:location]).to eq(id: pune.id, name: 'Pune')

      {
        { location_id: pune.id } => [a, b], { grade_id: class9.id } => [b], { course_id: course11.id } => [a],
        { batch_type: 'integrated' } => [a], { academic_year: '2025-26' } => [b], { active: 'false' } => [b], { q: 'class 9' } => [b]
      }.each do |filter, expected|
        get '/api/v1/batches', params: filter, headers: auth_headers(admin)
        expect(json[:data].pluck(:id)).to match_array(expected.map(&:id)), "filter #{filter}"
      end
    end

    it 'denies students and teacher writes' do
      get '/api/v1/batches', headers: auth_headers(student)
      expect(response).to have_http_status(:forbidden)
      post '/api/v1/batches', params: { course_id: course9.id, name: 'B', academic_year: '2026-27' }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end

    it 'updates and deactivates' do
      batch = create(:batch, course: course9)
      patch "/api/v1/batches/#{batch.id}", params: { active: false, name: 'Renamed' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(active: false, name: 'Renamed')
      expect(AuditLog.where(action: 'batches.update', auditable_id: batch.id)).to exist
    end

    it 'still refuses when the students are deactivated, because they stay in the batch' do
      batch = create(:batch, course: course9)
      create(:student_user, batch: batch).update!(active: false)
      delete "/api/v1/batches/#{batch.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('1 student', 'Move')
    end

    it 'returns 409 for a batch with students, 204 when empty' do
      batch = create(:batch, course: course9)
      create(:student_user, batch: batch)
      delete "/api/v1/batches/#{batch.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('cannot be deleted because it still has 1 student', 'Move the student to another batch first')
      expect(Batch.exists?(batch.id)).to be(true)
      empty = create(:batch, course: course9)
      delete "/api/v1/batches/#{empty.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:no_content)
    end
  end
end

# rubocop:enable RSpec/IndexedLet, RSpec/MultipleMemoizedHelpers
