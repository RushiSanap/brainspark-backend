module Api
  module V1
    class TeachersController < ApplicationController
      before_action :require_staff!, only: :index
      before_action :require_admin!, only: %i[destroy assignments]

      # GET /api/v1/teachers?q=&active=&sort=&dir=&page=&per_page=
      def index
        search = params.permit(:q, :active, :sort, :dir).to_h.merge(role: 'teacher')
        render_page(Users::Search.call(params: search), UserListSerializer)
      end

      # PUT /api/v1/teachers/:id/assignments  { assignments: [{ subject_id:, targets: [{ course_id:, batch_id: }] }] }
      # Sets the classes (or one batch of a class, with batch_id) the teacher teaches, for each subject listed; course_ids: [] is
      # shorthand for whole classes. 409 when another teacher already has that subject in a class or batch.
      def assignments
        teacher = User.find(params.expect(:id))
        permitted = params.permit(assignments: [:subject_id, { course_ids: [], targets: %i[course_id batch_id] }])[:assignments]
        result = Organisation::SaveTeacherAssignments.call(teacher: teacher, assignments: permitted)
        audit!('teachers.assign_classes', teacher, changeset: result.changeset)
        render_data(User.find(teacher.id), UserSerializer)
      end

      # DELETE /api/v1/teachers/:id  -> deletes a teacher nothing refers to; 409 when they have work or history (deactivate then)
      def destroy
        teacher = User.find(params.expect(:id))
        Users::DestroyTeacher.call(user: teacher, actor: current_user)
        audit!('teachers.delete', nil, metadata: { user_id: teacher.id, username: teacher.username, name: teacher.name })
        head :no_content
      end
    end
  end
end
