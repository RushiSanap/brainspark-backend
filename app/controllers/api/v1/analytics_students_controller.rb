module Api
  module V1
    class AnalyticsStudentsController < AnalyticsBaseController
      # GET /api/v1/analytics/students/:student_id
      def show
        student = access.student!(params[:student_id])
        render json: { data: Analytics::StudentReport.call(access: access, student: student) }
      end

      # GET /api/v1/analytics/students/:student_id/exams/:exam_id: one exam's answers, subject > section > chapter > topic
      def exam
        student = access.student!(params[:student_id])
        render json: { data: Analytics::StudentExamTree.call(access: access, student: student, exam_id: params.expect(:exam_id)) }
      end
    end
  end
end
