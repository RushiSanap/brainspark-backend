module Api
  module V1
    class TeachersController < ApplicationController
      before_action :require_staff!, only: :index
      before_action :require_admin!, only: :destroy

      # GET /api/v1/teachers?q=&active=&sort=&dir=&page=&per_page=
      def index
        search = params.permit(:q, :active, :sort, :dir).to_h.merge(role: 'teacher')
        render_page(Users::Search.call(params: search), UserListSerializer)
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
