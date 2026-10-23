module Api
  module V1
    class TeachersController < ApplicationController
      before_action :require_staff!

      # GET /api/v1/teachers?q=&active=&sort=&dir=&page=&per_page=
      def index
        search = params.permit(:q, :active, :sort, :dir).to_h.merge(role: 'teacher')
        render_page(Users::Search.call(params: search), UserListSerializer)
      end
    end
  end
end
