module Api
  module V1
    class AnalyticsRankListController < AnalyticsBaseController
      MAX_TOP = 100

      # GET /api/v1/exams/:exam_id/analytics/rank_list
      #   ?location_id=&batch_id=&batch_type=  ?q=name/username/roll  ?sort=rank|score|name|accuracy|percentile|time&dir=asc|desc
      #   ?top=10 (topper list, not paginated)   ?page=&per_page=   ?format=xlsx|pdf (whole filtered list)
      def index
        exam = load_exam!
        fmt = check_export_format!('xlsx', 'pdf')
        list = Analytics::RankList.new(exam: exam, filters: filters, batch_ids: people_batch_ids, query: params[:q],
                                       sort: params[:sort], dir: params[:dir])
        return export(exam, list, fmt) if fmt
        return render json: { data: AnalyticsRankRowSerializer.collection(list.top(top_limit)) } if params[:top].present?

        render_page(list.relation, AnalyticsRankRowSerializer)
      end

      private

      def top_limit
        params[:top].to_i.clamp(1, MAX_TOP)
      end

      def export(exam, list, fmt)
        relation = params[:top].present? ? list.top(top_limit) : list.relation
        rows = AnalyticsRankRowSerializer.collection(relation)
        bytes = Exports::RankList.call(exam: exam, rows: rows, format: fmt)
        name = Exports::XlsxBuilder.filename(exam.title, 'rank-list', fmt)
        return send_xlsx(bytes, name) if fmt == 'xlsx'

        send_export(bytes, type: Exports::PdfBuilder::TYPE, filename: name)
      end
    end
  end
end
