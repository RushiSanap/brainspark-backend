module Api
  module V1
    class MonitoringController < AnalyticsBaseController
      # GET /api/v1/exams/:exam_id/monitor?state=&location_id=&batch_id=&batch_type=
      # Poll-friendly: one roster query plus one attempts query, regardless of the number of students.
      def show
        exam = load_exam!
        board = Monitoring::Board.call(exam: exam, filters: filters, batch_ids: people_batch_ids, state: params[:state])
        render json: { data: board }
      end

      # POST /api/v1/exams/:exam_id/messages { student_ids?: [], title, body }
      def message
        exam = load_exam!
        sent = Monitoring::SendMessage.call(exam: exam, title: params.require(:title), body: params.require(:body),
                                            student_ids: params[:student_ids], batch_ids: people_batch_ids)
        audit!('monitoring.message', exam, changeset: { title: params[:title], recipients: sent },
                                           metadata: { student_ids: Array(params[:student_ids]).map(&:to_i).presence })
        render json: { data: { sent: sent } }, status: :created
      end
    end
  end
end
