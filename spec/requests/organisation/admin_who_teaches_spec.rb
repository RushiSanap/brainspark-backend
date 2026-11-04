require 'rails_helper'

RSpec.describe 'An admin who also teaches', type: :request do # rubocop:disable RSpec/MultipleMemoizedHelpers
  let(:admin) { create(:user, :admin) }
  let(:principal) { create(:user, :admin, name: 'Meera Kulkarni') }
  let(:grade) { create(:grade, level: 11) }
  let(:location) { create(:location, name: 'Kothrud') }
  let!(:course) { create(:course, location: location, grade: grade) }
  let(:physics) { create(:subject, name: 'Physics') }
  let!(:pcm) { create(:batch, course: course, name: 'PCM') }

  before do
    Taxonomy::Save.call(record: physics, attributes: {}, grade_ids: [grade.id])
    BatchSubject.create!(batch: pcm, subject: physics)
  end

  def make_teach(user, subject_ids: [physics.id])
    patch "/api/v1/users/#{user.id}", params: { also_teaches: true, subject_ids: subject_ids }, headers: auth_headers(admin), as: :json
  end

  it 'is listed with the teachers once they are marked as teaching, with their subjects' do
    get '/api/v1/teachers', headers: auth_headers(admin)
    expect(json[:data].pluck(:id)).not_to include(principal.id)
    make_teach(principal)
    expect(response).to have_http_status(:ok)
    expect(json[:data]).to include(role: 'admin', also_teaches: true)
    expect(json[:data][:teacher][:subject_ids]).to eq([physics.id])
    get '/api/v1/teachers', headers: auth_headers(admin)
    row = json[:data].find { |u| u[:id] == principal.id }
    expect(row).to include(role: 'admin', also_teaches: true)
    expect(row[:teacher][:subject_ids]).to eq([physics.id])
  end

  it 'can be given classes and batches like any teacher, and keeps seeing every student' do
    make_teach(principal)
    put "/api/v1/teachers/#{principal.id}/assignments", headers: auth_headers(admin), as: :json,
                                                        params: { assignments: [{ subject_id: physics.id, course_ids: [course.id] }] }
    expect(response).to have_http_status(:ok)
    expect(principal.reload.teaching_batch_ids).to eq([pcm.id])
    other = create(:batch, course: create(:course), name: 'X')
    create(:student_user, batch: pcm)
    create(:student_user, batch: other)
    get '/api/v1/students', headers: auth_headers(principal)
    expect(json[:data].size).to eq(2) # an admin is not narrowed to the batches they teach
  end

  it 'can be made the teacher of a subject in a class' do
    make_teach(principal)
    post '/api/v1/teaching_assignments', headers: auth_headers(admin), as: :json,
                                         params: { subject_id: physics.id, course_id: course.id, teacher_id: principal.id }
    expect(response).to have_http_status(:ok)
    expect(json[:data][:teacher][:id]).to eq(principal.id)
  end

  it 'loses the subjects and class assignments, but stays an admin, when they stop teaching' do
    make_teach(principal)
    put "/api/v1/teachers/#{principal.id}/assignments", headers: auth_headers(admin), as: :json,
                                                        params: { assignments: [{ subject_id: physics.id, course_ids: [course.id] }] }
    patch "/api/v1/users/#{principal.id}", params: { also_teaches: false }, headers: auth_headers(admin), as: :json
    expect(response).to have_http_status(:ok)
    expect(principal.reload).to be_admin
    expect(principal.teacher_subjects).to be_empty
    expect(principal.teaching_assignments).to be_empty
    expect(json[:data]).not_to have_key(:teacher)
    get '/api/v1/teachers', headers: auth_headers(admin)
    expect(json[:data].pluck(:id)).not_to include(principal.id)
  end

  it 'is not an assignable teacher until marked, and the flag means nothing for other roles' do
    put "/api/v1/teachers/#{principal.id}/assignments", headers: auth_headers(admin), as: :json,
                                                        params: { assignments: [{ subject_id: physics.id, course_ids: [course.id] }] }
    expect(response).to have_http_status(:unprocessable_content)
    teacher = create(:teacher_user)
    patch "/api/v1/users/#{teacher.id}", params: { also_teaches: true }, headers: auth_headers(admin), as: :json
    expect(teacher.reload.also_teaches).to be(false)
  end

  it 'cannot be deleted from the Teachers page' do
    make_teach(principal)
    delete "/api/v1/teachers/#{principal.id}", headers: auth_headers(admin)
    expect(response).to have_http_status(:unprocessable_content)
    expect(User.exists?(principal.id)).to be(true)
  end
end
