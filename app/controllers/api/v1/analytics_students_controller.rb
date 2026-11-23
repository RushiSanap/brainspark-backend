module Api
  module V1
    class AnalyticsStudentsController < AnalyticsBaseController
      # GET /api/v1/analytics/students/:student_id
      def show
        student = access.student!(params[:student_id])
        render json: { data: Analytics::StudentReport.call(access: access, student: student) }
      end

      # GET /api/v1/analytics/students/:student_id/progress?level=subject|section|chapter|topic&node_id=: accuracy exam by exam
      def progress
        student = access.student!(params[:student_id])
        render json: { data: Analytics::StudentNodeProgress.call(access: access, student: student, level: params.expect(:level),
                                                                 node_id: params.expect(:node_id)) }
      end

      # GET /api/v1/analytics/students/:student_id/tree: the answers across every exam, subject > section > chapter > topic
      def tree
        student = access.student!(params[:student_id])
        render json: { data: Analytics::StudentProgressTree.call(access: access, student: student) }
      end

      # GET /api/v1/analytics/students/:student_id/subjects: accuracy by subject across every exam the student took
      def subjects
        student = access.student!(params[:student_id])
        render json: { data: Analytics::StudentSubjects.call(access: access, student: student) }
      end

      # GET /api/v1/analytics/students/:student_id/exams/:exam_id/questions?exam_question_ids=1,2,3: several questions at once
      def questions
        student = access.student!(params[:student_id])
        ids = params[:exam_question_ids].to_s.split(',')
        render json: { data: Analytics::StudentQuestions.call(access: access, student: student, exam_id: params.expect(:exam_id), exam_question_ids: ids) }
      end

      # GET /api/v1/analytics/students/:student_id/exams/:exam_id/questions/:exam_question_id: one question and the student's answer
      def question
        student = access.student!(params[:student_id])
        render json: { data: Analytics::StudentQuestion.call(access: access, student: student, exam_id: params.expect(:exam_id),
                                                             exam_question_id: params.expect(:exam_question_id)) }
      end

      # GET /api/v1/analytics/students/:student_id/exams/:exam_id: one exam's answers, subject > section > chapter > topic
      def exam
        student = access.student!(params[:student_id])
        render json: { data: Analytics::StudentExamTree.call(access: access, student: student, exam_id: params.expect(:exam_id)) }
      end
    end
  end
end
