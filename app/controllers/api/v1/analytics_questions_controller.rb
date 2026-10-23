module Api
  module V1
    class AnalyticsQuestionsController < AnalyticsBaseController
      # GET /api/v1/exams/:exam_id/analytics/questions/:exam_question_id/students
      #   ?outcome=attempted(default)|all|skipped|correct|wrong|partial|unattempted|dropped
      #   ?location_id=&batch_id=&batch_type=  ?sort=name|time|marks|outcome&dir=  ?page=&per_page=  ?format=xlsx|csv
      def students
        exam = load_exam!
        fmt = check_export_format!('xlsx', 'csv')
        question = exam.exam_questions.find(params.expect(:exam_question_id))
        relation = Analytics::QuestionStudents.new(exam: exam, exam_question: question, filters: filters, batch_ids: people_batch_ids,
                                                   outcome: params[:outcome], sort: params[:sort], dir: params[:dir]).relation
        return render_page(relation, AnalyticsDrilldownRowSerializer) unless fmt

        number = exam.exam_questions.pluck(:id).index(question.id).to_i + 1
        rows = AnalyticsDrilldownRowSerializer.collection(relation)
        data = Exports::QuestionStudents.call(exam: exam, number: number, rows: rows, format: fmt)
        name = Exports::XlsxBuilder.filename(exam.title, "q#{number}", 'students', fmt)
        return send_xlsx(data, name) if fmt == 'xlsx'

        send_export(data, type: 'text/csv', filename: name)
      end
    end
  end
end
