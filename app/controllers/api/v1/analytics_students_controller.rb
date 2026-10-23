module Api
  module V1
    class AnalyticsStudentsController < AnalyticsBaseController
      # GET /api/v1/analytics/students/:student_id
      def show
        student = access.student!(params[:student_id])
        render json: { data: Analytics::StudentReport.call(access: access, student: student) }
      end
    end
  end
end
