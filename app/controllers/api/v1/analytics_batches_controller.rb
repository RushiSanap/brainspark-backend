module Api
  module V1
    class AnalyticsBatchesController < AnalyticsBaseController
      # GET /api/v1/analytics/batches/:batch_id?exams=5 (heat map exams)&trend_exams=20  ?format=xlsx
      def show
        fmt = check_export_format!('xlsx')
        batch = access.batch!(params[:batch_id])
        report = Analytics::BatchReport.call(access: access, batch: batch, exams: params[:exams].presence || Analytics::Heatmap::DEFAULT_EXAMS,
                                             trend_exams: params[:trend_exams].presence || Analytics::BatchReport::DEFAULT_TREND)
        return render json: { data: report } unless fmt

        send_xlsx(Exports::BatchReport.call(report: report), Exports::XlsxBuilder.filename(batch.name, 'batch-report', 'xlsx'))
      end
    end
  end
end
