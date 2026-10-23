module Api
  module V1
    class AnalyticsBreakdownController < AnalyticsBaseController
      # GET /api/v1/exams/:exam_id/analytics/breakdown?level=part|section|chapter|topic|question (default chapter)
      #   ?location_id=&batch_id=&batch_type=   ?format=xlsx|pdf
      def show
        exam = load_exam!
        fmt = check_export_format!('xlsx', 'pdf')
        data = Analytics::ExamBreakdown.call(exam: exam, level: params[:level].presence || 'chapter', filters: filters)
        return render json: { data: data } unless fmt

        bytes = Exports::QuestionAnalytics.call(exam: exam, breakdown: data, format: fmt)
        name = Exports::XlsxBuilder.filename(exam.title, data[:level], 'analytics', fmt)
        return send_xlsx(bytes, name) if fmt == 'xlsx'

        send_export(bytes, type: Exports::PdfBuilder::TYPE, filename: name)
      end
    end
  end
end
