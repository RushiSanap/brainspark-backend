require 'rails_helper'

RSpec.describe 'Deleting a teacher', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:teacher_user) }

  describe 'DELETE /api/v1/teachers/:id' do
    it 'deletes a teacher nothing refers to, with their subject and batch links' do
      batch = create(:batch)
      teacher.teacher_subjects.create!(subject: create(:subject))
      TeacherBatch.create!(teacher: teacher, batch: batch)

      delete "/api/v1/teachers/#{teacher.id}", headers: auth_headers(admin)

      expect(response).to have_http_status(:no_content)
      expect(User.exists?(teacher.id)).to be(false)
      expect(TeacherSubject.where(teacher_id: teacher.id)).not_to exist
      expect(TeacherBatch.where(teacher_id: teacher.id)).not_to exist
      expect(Batch.exists?(batch.id)).to be(true)
      expect(AuditLog.where(action: 'teachers.delete')).to exist
    end

    it 'refuses a teacher who created questions and says to deactivate instead' do
      create(:question, created_by: teacher)

      delete "/api/v1/teachers/#{teacher.id}", headers: auth_headers(admin)

      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('1 question').and include('Deactivate the teacher instead')
      expect(User.exists?(teacher.id)).to be(true)
    end

    it 'refuses a teacher who has left an audit trail' do
      AuditLog.record!(actor: teacher, action: 'auth.login')

      delete "/api/v1/teachers/#{teacher.id}", headers: auth_headers(admin)

      expect(response).to have_http_status(:conflict)
      expect(json[:errors].first).to include('1 audit entry')
      expect(User.exists?(teacher.id)).to be(true)
    end

    it 'only deletes teachers' do
      student = create(:student_user)

      delete "/api/v1/teachers/#{student.id}", headers: auth_headers(admin)

      expect(response).to have_http_status(:unprocessable_content)
      expect(User.exists?(student.id)).to be(true)
    end

    it 'is for admins only' do
      delete "/api/v1/teachers/#{teacher.id}", headers: auth_headers(create(:teacher_user))
      expect(response).to have_http_status(:forbidden)
      delete "/api/v1/teachers/#{teacher.id}", headers: auth_headers(create(:student_user))
      expect(response).to have_http_status(:forbidden)
      expect(User.exists?(teacher.id)).to be(true)
    end

    it 'answers 404 for an unknown id' do
      delete '/api/v1/teachers/0', headers: auth_headers(admin)
      expect(response).to have_http_status(:not_found)
    end
  end
end
