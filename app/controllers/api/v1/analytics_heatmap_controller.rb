module Api
  module V1
    class AnalyticsHeatmapController < AnalyticsBaseController
      # GET /api/v1/analytics/heatmap?batch_ids[]=1&batch_ids[]=2&exams=5
      def show
        ids = Array(params[:batch_ids]).compact_blank
        raise UnprocessableError, 'batch_ids[] is required' if ids.empty?

        data = Analytics::Heatmap.call(access: access, batch_ids: ids, exams: params[:exams].presence || Analytics::Heatmap::DEFAULT_EXAMS)
        render json: { data: data }
      end
    end
  end
end
