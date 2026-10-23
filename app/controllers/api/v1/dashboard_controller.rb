module Api
  module V1
    class DashboardController < ApplicationController
      # GET /api/v1/dashboard/admin
      def admin
        require_admin!
        render json: { data: Organisation::Dashboard.call(user: current_user) }
      end

      # GET /api/v1/dashboard/teacher
      def teacher
        require_role!(:teacher)
        render json: { data: Organisation::Dashboard.call(user: current_user) }
      end
    end
  end
end
