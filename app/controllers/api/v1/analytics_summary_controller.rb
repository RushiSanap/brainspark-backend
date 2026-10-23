module Api
  module V1
    class AnalyticsSummaryController < AnalyticsBaseController
      # GET /api/v1/exams/:exam_id/analytics/summary
      #   ?location_id=&batch_id=&batch_type=  filters
      #   ?group_by=batch|location|batch_type  comparisons      ?bucket_width=  histogram bucket width
      #   ?list=absent|not_started|started|submitted|auto_submitted|in_progress  paginated student list (+ ?format=xlsx)
      def show
        exam = load_exam!
        return student_list(exam) if params[:list].present?

        data = Analytics::ExamSummary.call(exam: exam, filters: filters, group_by: params[:group_by], bucket_width: params[:bucket_width])
        render json: { data: data }
      end

      private

      def student_list(exam)
        fmt = check_export_format!('xlsx')
        roster = Analytics::Roster.new(exam: exam, filters: filters, batch_ids: people_batch_ids)
        relation = roster.list(params[:list]).select(Arel.sql(AnalyticsStudentRowSerializer::SELECT))
                         .order(Arel.sql('u.name ASC, exam_students.id ASC'))
        return render_page(relation, AnalyticsStudentRowSerializer) unless fmt

        rows = AnalyticsStudentRowSerializer.collection(relation)
        send_xlsx(Exports::StudentList.call(exam: exam, rows: rows, list: params[:list]),
                  Exports::XlsxBuilder.filename(exam.title, params[:list], 'xlsx'))
      end
    end
  end
end
