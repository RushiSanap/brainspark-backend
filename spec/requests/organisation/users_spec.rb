require 'rails_helper'

# rubocop:disable RSpec/LetSetup, RSpec/MessageSpies, RSpec/MultipleMemoizedHelpers

RSpec.describe 'Users', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:teacher_user) }
  let(:student) { create(:student_user) }
  let(:grade) { create(:grade, level: 11) }
  let(:course) { create(:course, grade: grade, location: create(:location, name: 'Pune'), name: 'JEE') }
  let(:batch) { create(:batch, course: course, name: 'A1', batch_type: 'regular') }
  let(:other_batch) { create(:batch, course: course, name: 'B1', batch_type: 'integrated') }
  let(:png) do
    Rack::Test::UploadedFile.new(StringIO.new(Base64.decode64('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==')),
                                 'image/png', original_filename: 'me.png')
  end

  describe 'permissions' do
    it 'allows only admins' do
      [teacher, student].each do |user|
        get '/api/v1/users', headers: auth_headers(user)
        expect(response).to have_http_status(:forbidden)
        post '/api/v1/users', params: { role: 'teacher', name: 'x', username: 'xx', password: 'secret1' }, headers: auth_headers(user)
        expect(response).to have_http_status(:forbidden)
        post "/api/v1/users/#{admin.id}/reset_password", headers: auth_headers(user)
        expect(response).to have_http_status(:forbidden)
        delete "/api/v1/users/#{admin.id}", headers: auth_headers(user)
        expect(response).to have_http_status(:forbidden)
      end
      expect(admin.reload.active).to be(true)
    end

    it 'requires sign in' do
      get '/api/v1/users'
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /api/v1/users' do
    let!(:asha) do
      create(:student_user, name: 'Asha Rao', username: 'asha', batch: batch, roll_number: 'R-17').tap do |u|
        u.update!(email: 'asha@example.com', mobile: '99999')
      end
    end
    let!(:ravi) { create(:student_user, name: 'Ravi', username: 'ravi', batch: other_batch).tap { |u| u.update!(active: false) } }
    let!(:teach) { create(:teacher_user, name: 'Mrs Mehta', username: 'mehta') }

    it 'lists paginated users without credentials', doc: 'users_index' do
      get '/api/v1/users', params: { per_page: 2, sort: 'name' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:meta]).to include(page: 1, per_page: 2, total: 4, pages: 2)
      expect(response.body).not_to include('password')
      expect(json[:data].pluck(:name)).to eq(json[:data].pluck(:name).sort_by(&:downcase))
    end

    it 'shows student details in the row' do
      get '/api/v1/users', params: { q: 'asha' }, headers: auth_headers(admin)
      row = json[:data].first
      expect(row).to include(username: 'asha', role: 'student', active: true)
      expect(row[:student]).to include(roll_number: 'R-17')
      expect(row[:student][:batch]).to include(id: batch.id, name: 'A1')
      expect(row[:student][:location]).to include(name: 'Pune')
      expect(row[:student][:grade]).to include(level: 11)
    end

    it 'searches by name, username, roll number, email and mobile' do
      %w[Rao ASHA R-17 asha@example 9999].each do |q|
        get '/api/v1/users', params: { q: q }, headers: auth_headers(admin)
        expect(json[:data].pluck(:username)).to eq(['asha']), "query #{q}"
      end
    end

    it 'filters by role, batch, location, grade and active' do
      get '/api/v1/users', params: { role: 'teacher' }, headers: auth_headers(admin)
      expect(json[:data].pluck(:username)).to eq(['mehta'])
      expect(json[:data].first[:teacher]).to eq(subject_ids: [], assignments: [], class_count: 0)
      get '/api/v1/users', params: { batch_id: other_batch.id }, headers: auth_headers(admin)
      expect(json[:data].pluck(:username)).to eq(['ravi'])
      get '/api/v1/users', params: { location_id: course.location_id, grade_id: grade.id, active: 'true' }, headers: auth_headers(admin)
      expect(json[:data].pluck(:username)).to eq(['asha'])
      get '/api/v1/users', params: { active: 'false' }, headers: auth_headers(admin)
      expect(json[:data].pluck(:username)).to eq(['ravi'])
    end
  end

  describe 'POST /api/v1/users' do
    let(:subject_a) { create(:subject, name: 'Physics') }
    let(:student_params) do
      { role: 'student', name: 'Meera Joshi', username: 'meera', password: 'secret12', batch_id: batch.id, roll_number: '21',
        date_of_birth: '2009-05-14', gender: 'female', parent_name: 'Anil Joshi', parent_mobile: '9822000000',
        parent_email: 'anil@example.com', extra_time_percent: 25, notes: 'Needs a scribe', email: 'meera@example.com',
        mobile: '9822111111' }
    end

    it 'creates a student with the full profile, enrollment and roster sync', doc: 'users_create_student' do
      expect(Exams::SyncRoster).to receive(:call).with(student: an_instance_of(User)).once
      post '/api/v1/users', params: student_params, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      data = json[:data]
      expect(data).to include(username: 'meera', role: 'student', active: true, email: 'meera@example.com')
      expect(data[:student]).to include(roll_number: '21', date_of_birth: '2009-05-14', gender: 'female', parent_name: 'Anil Joshi',
                                        parent_mobile: '9822000000', parent_email: 'anil@example.com', extra_time_percent: 25,
                                        notes: 'Needs a scribe')
      expect(data[:student][:batch]).to include(id: batch.id, batch_type: 'regular')
      expect(json).not_to have_key(:meta)
      expect(response.body).not_to include('secret12')
      user = User.find(data[:id])
      expect(user.authenticate('secret12')).to be_truthy
      enrollments = user.student_profile.batch_enrollments
      expect(enrollments.count).to eq(1)
      expect(enrollments.first).to have_attributes(batch_id: batch.id, ended_on: nil, started_on: Date.current)
      log = AuditLog.find_by!(action: 'users.create', auditable_id: user.id)
      expect(log.actor).to eq(admin)
      expect(log.changeset.to_s).not_to include('password')
    end

    it 'generates a password when none is given and returns it once' do
      post '/api/v1/users', params: student_params.except(:password), headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      password = json[:meta][:generated_password]
      expect(password.length).to eq(8)
      expect(User.find(json[:data][:id]).authenticate(password)).to be_truthy
      get "/api/v1/users/#{json[:data][:id]}", headers: auth_headers(admin)
      expect(json).not_to have_key(:meta)
    end

    it 'uploads a photo with multipart', doc: nil do
      post '/api/v1/users', params: student_params.merge(photo: png), headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data][:photo_url]).to be_present
    end

    it 'rejects non-image photos' do
      txt = Rack::Test::UploadedFile.new(StringIO.new('hello'), 'text/plain', original_filename: 'x.txt')
      post '/api/v1/users', params: student_params.merge(photo: txt), headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(User.find_by(username: 'meera')).to be_nil
    end

    it 'creates a teacher with subjects; classes are assigned separately', doc: 'users_create_teacher' do
      post '/api/v1/users', params: { role: 'teacher', name: 'Mr Rao', username: 'rao', password: 'secret12',
                                      subject_ids: [subject_a.id], batch_ids: [batch.id, other_batch.id] }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data][:teacher]).to eq(subject_ids: [subject_a.id], assignments: [], class_count: 0, batch_ids: [])
    end

    it 'creates an admin' do
      post '/api/v1/users', params: { role: 'admin', name: 'Boss', username: 'boss', password: 'secret12' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data][:role]).to eq('admin')
    end

    it 'enforces unique usernames case-insensitively' do
      create(:user, username: 'Meera')
      post '/api/v1/users', params: student_params, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors]).to include('Username has already been taken')
    end

    it 'validates input', doc: 'users_create_invalid' do
      post '/api/v1/users', params: { role: 'student', name: '', username: 'a b', password: '123' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      post '/api/v1/users', params: student_params.merge(role: 'wizard'), headers: auth_headers(admin)
      expect(json[:errors]).to eq(['Role must be one of: admin, teacher, student.'])
      post '/api/v1/users', params: student_params.merge(date_of_birth: 'nope'), headers: auth_headers(admin)
      expect(json[:errors].first).to include('valid date')
      post '/api/v1/users', params: student_params.merge(gender: 'robot'), headers: auth_headers(admin)
      expect(json[:errors].first).to include('Gender')
      post '/api/v1/users', params: student_params.merge(batch_id: 0), headers: auth_headers(admin)
      expect(json[:errors]).to eq(['The selected batch does not exist.'])
      post '/api/v1/users', params: student_params.merge(extra_time_percent: 500), headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      post '/api/v1/users', params: student_params.merge(parent_email: 'bad'), headers: auth_headers(admin)
      expect(json[:errors].first).to include('Parent email')
      post '/api/v1/users', params: student_params.merge(password: 'abc'), headers: auth_headers(admin)
      expect(json[:errors].first).to include('at least 6')
      expect(User.where(username: 'meera')).not_to exist
    end

    it 'rejects a duplicate roll number within the batch and rolls back the user' do
      create(:student_user, batch: batch, roll_number: '21')
      post '/api/v1/users', params: student_params, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(json[:errors]).to include('Roll number has already been taken')
      expect(User.where(username: 'meera')).not_to exist
    end

    it 'rejects unknown teacher subject ids' do
      post '/api/v1/users', params: { role: 'teacher', name: 'T', username: 'tt', password: 'secret12', subject_ids: [0] },
                            headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(User.where(username: 'tt')).not_to exist
    end
  end

  describe 'GET /api/v1/users/:id' do
    it 'shows a user', doc: 'users_show' do
      user = create(:student_user, batch: batch)
      get "/api/v1/users/#{user.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(id: user.id, role: 'student')
      expect(response.body).not_to include('password_digest')
      expect(response.body).not_to include('"password"')
    end

    it 'returns 404 for unknown users' do
      get '/api/v1/users/0', headers: auth_headers(admin)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'PATCH /api/v1/users/:id' do
    let!(:user) { create(:student_user, batch: batch, roll_number: '5') }

    it 'updates profile fields and audits the change', doc: 'users_update' do
      patch "/api/v1/users/#{user.id}", params: { name: 'New Name', parent_mobile: '9000000000', extra_time_percent: 10, notes: 'x' },
                                        headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(name: 'New Name')
      expect(json[:data][:student]).to include(parent_mobile: '9000000000', extra_time_percent: 10, roll_number: '5')
      log = AuditLog.find_by!(action: 'users.update', auditable_id: user.id)
      expect(log.changeset).to include('name' => [user.name, 'New Name'], 'student.extra_time_percent' => [0, 10])
    end

    it 'closes the open enrollment and opens a new one when the batch changes, then syncs the roster' do
      expect(Exams::SyncRoster).to receive(:call).with(student: user).once
      patch "/api/v1/users/#{user.id}", params: { batch_id: other_batch.id }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data][:student][:batch][:id]).to eq(other_batch.id)
      enrollments = user.student_profile.batch_enrollments.order(:id)
      expect(enrollments.count).to eq(2)
      expect(enrollments.first.ended_on).to eq(Date.current)
      expect(enrollments.last).to have_attributes(batch_id: other_batch.id, ended_on: nil)
      expect(AuditLog.find_by(action: 'users.update').changeset['student.batch_id']).to eq([batch.id, other_batch.id])
    end

    it 'does not touch enrollments or sync when the batch is unchanged' do
      expect(Exams::SyncRoster).not_to receive(:call)
      patch "/api/v1/users/#{user.id}", params: { batch_id: batch.id, name: 'Same Batch' }, headers: auth_headers(admin)
      expect(user.student_profile.batch_enrollments.count).to eq(1)
    end

    it 'creates the first enrollment when a student without a batch gets one' do
      loner = create(:user, role: 'student')
      loner.create_student_profile!
      patch "/api/v1/users/#{loner.id}", params: { batch_id: batch.id }, headers: auth_headers(admin)
      expect(loner.student_profile.batch_enrollments.pluck(:batch_id, :ended_on)).to eq([[batch.id, nil]])
    end

    it 'removes the batch with a blank batch_id' do
      patch "/api/v1/users/#{user.id}", params: { batch_id: '' }, headers: auth_headers(admin)
      expect(json[:data][:student][:batch]).to be_nil
      expect(user.student_profile.batch_enrollments.pluck(:ended_on)).to all(be_present)
    end

    it 'replaces teacher assignments' do
      physics = create(:subject, name: 'Physics')
      chem = create(:subject, name: 'Chem')
      t = create(:teacher_user)
      patch "/api/v1/users/#{t.id}", params: { subject_ids: [physics.id, chem.id] }, headers: auth_headers(admin)
      expect(json[:data][:teacher][:subject_ids]).to contain_exactly(physics.id, chem.id)
      assign_teacher(t, batch, subject: physics)
      patch "/api/v1/users/#{t.id}", params: { subject_ids: [chem.id] }, headers: auth_headers(admin)
      expect(json[:data][:teacher]).to eq(subject_ids: [chem.id], assignments: [], class_count: 0, batch_ids: []) # Physics took its class with it
      expect(AuditLog.where(action: 'users.update', auditable_id: t.id).last.changeset).to include('teacher.assignments_removed' => [1, 0])
    end

    it 'replaces and removes the photo' do
      patch "/api/v1/users/#{user.id}", params: { photo: png }, headers: auth_headers(admin)
      expect(json[:data][:photo_url]).to be_present
      patch "/api/v1/users/#{user.id}", params: { remove_photo: true }, headers: auth_headers(admin)
      expect(json[:data][:photo_url]).to be_nil
    end

    it 'rejects role changes, duplicate usernames and bad data' do
      patch "/api/v1/users/#{user.id}", params: { role: 'admin' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      create(:user, username: 'taken')
      patch "/api/v1/users/#{user.id}", params: { username: 'TAKEN' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      patch "/api/v1/users/#{user.id}", params: { name: '' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.name).not_to eq('')
    end

    it 'can reactivate' do
      user.update!(active: false)
      patch "/api/v1/users/#{user.id}", params: { active: true }, headers: auth_headers(admin)
      expect(json[:data][:active]).to be(true)
    end

    it 'is admin only' do
      patch "/api/v1/users/#{user.id}", params: { name: 'Hacked' }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      expect(user.reload.name).not_to eq('Hacked')
    end
  end

  describe 'DELETE /api/v1/users/:id' do
    it 'deactivates instead of deleting', doc: 'users_deactivate' do
      user = create(:student_user)
      delete "/api/v1/users/#{user.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data][:active]).to be(false)
      expect(User.exists?(user.id)).to be(true)
      expect(AuditLog.where(action: 'users.deactivate', auditable_id: user.id)).to exist
    end

    it 'revokes the sessions of the deactivated user' do
      user = create(:student_user)
      headers = auth_headers(user)
      delete "/api/v1/users/#{user.id}", headers: auth_headers(admin)
      get '/api/v1/auth/me', headers: headers
      expect(response).to have_http_status(:unauthorized)
    end

    it 'does not let an admin deactivate themselves' do
      delete "/api/v1/users/#{admin.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(admin.reload.active).to be(true)
    end
  end

  describe 'POST /api/v1/users/:id/reset_password' do
    let!(:user) { create(:student_user) }

    it 'returns a new generated password once and forces a change by default', doc: 'users_reset_password' do
      user.update!(failed_login_attempts: 4)
      post "/api/v1/users/#{user.id}/reset_password", headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      password = json[:data][:password]
      expect(password.length).to eq(8)
      expect(json[:data]).to include(user_id: user.id, username: user.username, must_change_password: true)
      expect(user.reload.authenticate(password)).to be_truthy
      expect(user.must_change_password).to be(true)
      log = AuditLog.find_by!(action: 'users.reset_password', auditable_id: user.id)
      expect(log.to_json).not_to include(password)
    end

    it 'honours must_change_password=false and an explicit password' do
      post "/api/v1/users/#{user.id}/reset_password", params: { must_change_password: false, password: 'chosen99' },
                                                      headers: auth_headers(admin)
      expect(json[:data]).to include(password: 'chosen99', must_change_password: false)
      expect(user.reload.must_change_password).to be(false)
    end

    it 'rejects a too-short password' do
      post "/api/v1/users/#{user.id}/reset_password", params: { password: 'abc' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'revokes existing sessions' do
      headers = auth_headers(user)
      post "/api/v1/users/#{user.id}/reset_password", headers: auth_headers(admin)
      get '/api/v1/auth/me', headers: headers
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /api/v1/users/:id/enrollments' do
    it 'returns the batch history, newest first', doc: 'users_enrollments' do
      user = create(:student_user, batch: batch)
      patch "/api/v1/users/#{user.id}", params: { batch_id: other_batch.id }, headers: auth_headers(admin)
      get "/api/v1/users/#{user.id}/enrollments", headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data].size).to eq(2)
      expect(json[:data].first).to include(current: true, ended_on: nil)
      expect(json[:data].first[:batch]).to include(id: other_batch.id)
      expect(json[:data].last).to include(current: false)
    end

    it 'is only for students and only for admins' do
      get "/api/v1/users/#{teacher.id}/enrollments", headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      get "/api/v1/users/#{student.id}/enrollments", headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end
  end
end

# rubocop:enable RSpec/LetSetup, RSpec/MessageSpies, RSpec/MultipleMemoizedHelpers
