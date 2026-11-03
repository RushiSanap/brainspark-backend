require 'rails_helper'

# rubocop:disable RSpec/MultipleMemoizedHelpers, RSpec/LetSetup

RSpec.describe 'Teaching assignments', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:class11) { create(:grade, level: 11) }
  let(:class12) { create(:grade, level: 12) }
  let(:kothrud) { create(:location, name: 'Kothrud') }
  let(:hadapsar) { create(:location, name: 'Hadapsar') }
  let!(:k11) { create(:course, location: kothrud, grade: class11) }
  let!(:k12) { create(:course, location: kothrud, grade: class12) }
  let!(:h11) { create(:course, location: hadapsar, grade: class11) }
  let(:physics) { create(:subject, name: 'Physics') }
  let(:chemistry) { create(:subject, name: 'Chemistry') }
  let(:meera) { create(:teacher_user, name: 'Meera Kulkarni') }
  let(:rahul) { create(:teacher_user, name: 'Rahul Joshi') }

  before do
    [physics, chemistry].each { |s| Taxonomy::Save.call(record: s, attributes: {}, grade_ids: [class11.id, class12.id]) }
    meera.teacher_subjects.create!(subject: physics)
    meera.teacher_subjects.create!(subject: chemistry)
    rahul.teacher_subjects.create!(subject: physics)
  end

  def put_classes(teacher, assignments, as: admin)
    put "/api/v1/teachers/#{teacher.id}/assignments", params: { assignments: assignments }, headers: auth_headers(as), as: :json
  end

  describe 'PUT /api/v1/teachers/:id/assignments' do
    it 'gives a teacher one or many classes for each subject', doc: 'teachers_assign_classes' do
      put_classes(meera, [{ subject_id: physics.id, course_ids: [k11.id, k12.id, h11.id] }, { subject_id: chemistry.id, course_ids: [k11.id] }])
      expect(response).to have_http_status(:ok)
      expect(json[:data][:teacher][:class_count]).to eq(3)
      expect(json[:data][:teacher][:assignments]).to contain_exactly(
        { subject_id: physics.id, course_id: k11.id, batch_id: nil }, { subject_id: physics.id, course_id: k12.id, batch_id: nil },
        { subject_id: physics.id, course_id: h11.id, batch_id: nil }, { subject_id: chemistry.id, course_id: k11.id, batch_id: nil }
      )
      expect(AuditLog.where(action: 'teachers.assign_classes', auditable_id: meera.id)).to exist
    end

    it 'replaces the classes of the listed subjects only, and clears one with an empty list' do
      put_classes(meera, [{ subject_id: physics.id, course_ids: [k11.id, k12.id] }, { subject_id: chemistry.id, course_ids: [k11.id] }])
      put_classes(meera, [{ subject_id: physics.id, course_ids: [k12.id] }])
      expect(meera.teaching_assignments.pluck(:subject_id, :course_id)).to contain_exactly([physics.id, k12.id], [chemistry.id, k11.id])
      put_classes(meera, [{ subject_id: chemistry.id, course_ids: [] }])
      expect(meera.teaching_assignments.pluck(:subject_id, :course_id)).to eq([[physics.id, k12.id]])
    end

    it 'refuses a second teacher for the same subject in the same class and names the first', doc: 'teachers_assign_classes_conflict' do
      put_classes(meera, [{ subject_id: physics.id, course_ids: [k11.id] }])
      put_classes(rahul, [{ subject_id: physics.id, course_ids: [k12.id, k11.id] }])
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to eq('Physics in Class 11 · Kothrud is already taught by Meera Kulkarni.')
      expect(rahul.teaching_assignments).to be_empty # all or nothing
    end

    it 'lets two teachers share a class when they teach different subjects, and a subject in different classes' do
      put_classes(meera, [{ subject_id: chemistry.id, course_ids: [k11.id] }, { subject_id: physics.id, course_ids: [k11.id] }])
      put_classes(rahul, [{ subject_id: physics.id, course_ids: [k12.id, h11.id] }])
      expect(response).to have_http_status(:ok)
    end

    it 'keeps what the teacher already has when saving it again' do
      put_classes(meera, [{ subject_id: physics.id, course_ids: [k11.id] }])
      put_classes(meera, [{ subject_id: physics.id, course_ids: [k11.id, k12.id] }])
      expect(response).to have_http_status(:ok)
      expect(meera.teaching_assignments.count).to eq(2)
    end

    it 'only accepts the teacher\'s own subjects' do
      put_classes(rahul, [{ subject_id: chemistry.id, course_ids: [k11.id] }])
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('Rahul Joshi does not teach Chemistry')
    end

    it 'only accepts classes that study the subject' do
      class9 = create(:grade, level: 9)
      c9 = create(:course, location: kothrud, grade: class9)
      put_classes(meera, [{ subject_id: physics.id, course_ids: [c9.id] }])
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('not taught in Class 9')
      put_classes(meera, [{ subject_id: physics.id, course_ids: [0] }])
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('Unknown class ids')
    end

    it 'is for admins and only for teachers' do
      put_classes(meera, [{ subject_id: physics.id, course_ids: [k11.id] }], as: meera)
      expect(response).to have_http_status(:forbidden)
      put_classes(meera, [{ subject_id: physics.id, course_ids: [k11.id] }], as: create(:student_user))
      expect(response).to have_http_status(:forbidden)
      put_classes(admin, [{ subject_id: physics.id, course_ids: [k11.id] }])
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe 'GET /api/v1/teaching_assignments' do
    let!(:pcm) { create(:batch, course: k11, name: 'PCM') }
    let!(:pcb) { create(:batch, course: k11, name: 'PCB') }

    before do
      BatchSubject.create!(batch: pcm, subject: physics)
      BatchSubject.create!(batch: pcm, subject: chemistry)
      BatchSubject.create!(batch: pcb, subject: chemistry)
      put_classes(meera, [{ subject_id: physics.id, course_ids: [k11.id] }, { subject_id: chemistry.id, course_ids: [k11.id] }])
    end

    it 'lists who teaches what, where', doc: 'teaching_assignments_index' do
      get '/api/v1/teaching_assignments', headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:meta]).to include(total: 2)
      expect(json[:data].first).to include(
        subject: { id: chemistry.id, name: 'Chemistry' },
        teacher: { id: meera.id, name: 'Meera Kulkarni', username: meera.username }
      )
      expect(json[:data].first[:course]).to include(id: k11.id, location: { id: kothrud.id, name: 'Kothrud' })
      expect(json[:data].first[:course][:grade]).to include(level: 11)
    end

    it 'filters by subject, location, class and teacher, and searches' do
      get '/api/v1/teaching_assignments', params: { subject_id: physics.id }, headers: auth_headers(admin)
      expect(json[:data].map { |r| r[:subject][:name] }).to eq(['Physics'])
      get '/api/v1/teaching_assignments', params: { location_id: hadapsar.id }, headers: auth_headers(admin)
      expect(json[:data]).to be_empty
      get '/api/v1/teaching_assignments', params: { teacher_id: rahul.id }, headers: auth_headers(admin)
      expect(json[:data]).to be_empty
      get '/api/v1/teaching_assignments', params: { q: 'meera' }, headers: auth_headers(admin)
      expect(json[:meta][:total]).to eq(2)
    end

    it 'lists what a class studies that nobody teaches yet, when asked' do
      get '/api/v1/teaching_assignments', params: { status: 'unassigned' }, headers: auth_headers(admin)
      # Class 11 · Kothrud studies Physics and Chemistry (through PCM and PCB), both have a teacher: nothing is missing
      expect(json[:data]).to be_empty
      BatchSubject.create!(batch: pcb, subject: physics)
      TeachingAssignment.where(subject: physics, course: k11).destroy_all
      get '/api/v1/teaching_assignments', params: { status: 'unassigned' }, headers: auth_headers(admin)
      expect(json[:data].map { |r| [r[:subject][:name], r[:course][:id], r[:teacher]] }).to eq([['Physics', k11.id, nil]])
      get '/api/v1/teaching_assignments', params: { status: 'all' }, headers: auth_headers(admin)
      expect(json[:meta][:total]).to eq(2)
    end

    it 'treats a class without batches as studying its own subjects' do
      plain = Organisation::SaveCourse.call(attrs: { location_id: hadapsar.id, grade_id: create(:grade, level: 10).id, has_batches: false, subject_ids: [physics.id] }).course
      get '/api/v1/teaching_assignments', params: { status: 'unassigned', course_id: plain.id }, headers: auth_headers(admin)
      expect(json[:data].map { |r| r[:subject][:name] }).to eq(['Physics'])
    end

    it 'is readable by teachers and not by students, and pages' do
      get '/api/v1/teaching_assignments', params: { per_page: 1, page: 2 }, headers: auth_headers(rahul)
      expect(response).to have_http_status(:ok)
      expect(json[:data].size).to eq(1)
      expect(json[:meta]).to include(total: 2, pages: 2, page: 2)
      get '/api/v1/teaching_assignments', headers: auth_headers(create(:student_user))
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST /api/v1/teaching_assignments' do
    it 'sets, replaces and clears the teacher of a subject in a class', doc: 'teaching_assignments_set' do
      meera.teacher_subjects.find_or_create_by!(subject: physics)
      post '/api/v1/teaching_assignments', params: { subject_id: physics.id, course_id: k11.id, teacher_id: meera.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data][:teacher]).to include(id: meera.id)
      post '/api/v1/teaching_assignments', params: { subject_id: physics.id, course_id: k11.id, teacher_id: rahul.id }, headers: auth_headers(admin)
      expect(json[:data][:teacher]).to include(id: rahul.id)
      expect(TeachingAssignment.where(subject: physics, course: k11).pluck(:teacher_id)).to eq([rahul.id])
      post '/api/v1/teaching_assignments', params: { subject_id: physics.id, course_id: k11.id, teacher_id: '' }, headers: auth_headers(admin)
      expect(json[:data][:teacher]).to be_nil
      expect(TeachingAssignment.where(subject: physics, course: k11)).to be_empty
      expect(AuditLog.where(action: 'teaching_assignments.set').count).to eq(3)
    end

    it 'needs a teacher who teaches the subject, and a class that studies it' do
      post '/api/v1/teaching_assignments', params: { subject_id: chemistry.id, course_id: k11.id, teacher_id: rahul.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors].first).to include('Rahul Joshi does not teach Chemistry')
      post '/api/v1/teaching_assignments', params: { subject_id: physics.id, course_id: 0, teacher_id: rahul.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      post '/api/v1/teaching_assignments', params: { subject_id: physics.id, course_id: k11.id, teacher_id: create(:student_user).id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'is admin only' do
      post '/api/v1/teaching_assignments', params: { subject_id: physics.id, course_id: k11.id, teacher_id: meera.id }, headers: auth_headers(meera)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'what a teacher can see' do
    let!(:pcm) { create(:batch, course: k11, name: 'PCM') }
    let!(:pcb) { create(:batch, course: k11, name: 'PCB') }
    let!(:other_class) { create(:batch, course: h11, name: 'PCM') }

    before do
      BatchSubject.create!(batch: pcm, subject: physics)
      BatchSubject.create!(batch: pcm, subject: chemistry)
      BatchSubject.create!(batch: pcb, subject: chemistry)
      BatchSubject.create!(batch: other_class, subject: physics)
    end

    it 'covers the batches of the assigned classes that study the assigned subject' do
      put_classes(meera, [{ subject_id: physics.id, course_ids: [k11.id] }])
      expect(meera.reload.teaching_batch_ids).to eq([pcm.id])
      put_classes(meera, [{ subject_id: chemistry.id, course_ids: [k11.id] }])
      expect(meera.reload.teaching_batch_ids).to contain_exactly(pcm.id, pcb.id)
    end

    it 'follows the assignments when they change, and limits the students list to those batches' do
      student = create(:student_user, batch: pcm)
      create(:student_user, batch: pcb)
      create(:student_user, batch: other_class)
      put_classes(meera, [{ subject_id: physics.id, course_ids: [k11.id] }])
      get '/api/v1/students', headers: auth_headers(meera)
      expect(json[:data].pluck(:id)).to eq([student.id])
      put_classes(meera, [{ subject_id: physics.id, course_ids: [] }])
      get '/api/v1/students', headers: auth_headers(meera)
      expect(json[:data]).to be_empty
    end
  end
  describe 'assignments narrowed to a batch' do
    let!(:pcm) { create(:batch, course: k11, name: 'PCM') }
    let!(:pcb) { create(:batch, course: k11, name: 'PCB') }

    before do
      BatchSubject.create!(batch: pcm, subject: physics)
      BatchSubject.create!(batch: pcb, subject: physics)
    end

    def targets(*pairs)
      [{ subject_id: physics.id, targets: pairs.map { |course, batch| { course_id: course.id, batch_id: batch&.id } } }]
    end

    it 'gives a teacher one batch of a class and limits what they see to it' do
      put_classes(meera, targets([k11, pcm]))
      expect(response).to have_http_status(:ok)
      expect(json[:data][:teacher][:assignments]).to eq([{ subject_id: physics.id, course_id: k11.id, batch_id: pcm.id }])
      expect(meera.reload.teaching_batch_ids).to eq([pcm.id])
    end

    it 'lets two teachers share a class by batch' do
      put_classes(meera, targets([k11, pcm]))
      put_classes(rahul, targets([k11, pcb]))
      expect(response).to have_http_status(:ok)
      expect(rahul.reload.teaching_batch_ids).to eq([pcb.id])
    end

    it 'refuses a batch another teacher has and names them' do
      put_classes(meera, targets([k11, pcm]))
      put_classes(rahul, targets([k11, pcm]))
      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('Physics in Class 11 · Kothrud · PCM is already taught by Meera Kulkarni')
    end

    it 'refuses a whole class when another teacher has one of its batches, and the other way round' do
      put_classes(meera, targets([k11, pcm]))
      put_classes(rahul, targets([k11, nil]))
      expect(response).to have_http_status(:conflict)
      put_classes(meera, targets([k11, nil]))
      put_classes(rahul, targets([k11, pcb]))
      expect(response).to have_http_status(:conflict)
    end

    it 'refuses the whole class and a batch of it for the same teacher' do
      put_classes(meera, targets([k11, nil], [k11, pcm]))
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'refuses a batch of another class or one that does not study the subject' do
      other = create(:batch, course: h11, name: 'PCM')
      BatchSubject.create!(batch: other, subject: physics)
      put_classes(meera, targets([k11, other]))
      expect(response).to have_http_status(:unprocessable_content)
      put_classes(meera, [{ subject_id: chemistry.id, targets: [{ course_id: k11.id, batch_id: pcm.id }] }])
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'moves a teacher from the whole class to one batch in one save' do
      put_classes(meera, targets([k11, nil]))
      put_classes(meera, targets([k11, pcm]))
      expect(meera.teaching_assignments.pluck(:course_id, :batch_id)).to eq([[k11.id, pcm.id]])
    end

    it 'drops the assignment when the batch is deleted' do
      put_classes(meera, targets([k11, pcm]))
      pcm.destroy!
      expect(meera.teaching_assignments.count).to eq(0)
    end
  end
end
