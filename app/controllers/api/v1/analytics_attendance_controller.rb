module Api
  module V1
    class AnalyticsAttendanceController < AnalyticsBaseController
      # GET /api/v1/analytics/attendance?batch_id=&from=YYYY-MM-DD&to=YYYY-MM-DD&page=&per_page=
      # data.batches is the per-batch summary; data.students is paginated (meta describes the students list).
      def show
        data = Analytics::Attendance.call(access: access, batch_id: params[:batch_id], from: params[:from], to: params[:to])
        per = (params[:per_page].presence || Pagy::DEFAULT[:limit]).to_i.clamp(1, 200)
        page = [params[:page].to_i, 1].max
        students = data[:students]
        render json: { data: { batches: data[:batches], students: students.slice((page - 1) * per, per) || [] },
                       meta: { page: page, per_page: per, total: students.size, pages: [(students.size / per.to_f).ceil, 1].max } }
      end
    end
  end
end
