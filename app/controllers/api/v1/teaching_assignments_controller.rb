module Api
  module V1
    class TeachingAssignmentsController < ApplicationController
      before_action :require_staff!, only: :index
      before_action :require_admin!, only: :create

      # GET /api/v1/teaching_assignments?subject_id=&location_id=&grade_id=&course_id=&teacher_id=&q=&status=assigned|unassigned|all
      #     &page=&per_page=
      # Who teaches which subject in which class. Staff can read it; only admins change it.
      def index
        rows = Organisation::TeachingMap.call(params: params.permit(:subject_id, :location_id, :grade_id, :course_id, :teacher_id, :q,
                                                                    :status))
        per = [params[:per_page].presence&.to_i || Pagy::DEFAULT[:limit], 200].min
        page = [params[:page].presence&.to_i || 1, 1].max
        render json: { data: rows.slice((page - 1) * per, per) || [],
                       meta: { page: page, per_page: per, total: rows.size, pages: [(rows.size / per.to_f).ceil, 1].max } }
      end

      # POST /api/v1/teaching_assignments  { subject_id:, course_id:, teacher_id: }  (teacher_id empty = nobody teaches it)
      def create
        result = Organisation::SetSubjectTeacher.call(subject_id: params[:subject_id], course_id: params[:course_id],
                                                      teacher_id: params[:teacher_id])
        audit!('teaching_assignments.set', result.assignment, changeset: result.changeset,
                                                              metadata: params.permit(:subject_id, :course_id, :teacher_id).to_h)
        subject = Subject.find(params.expect(:subject_id))
        course = Course.includes(:location, :grade).find(params.expect(:course_id))
        render json: { data: Organisation::TeachingMap.row(subject: subject, course: course, teacher: result.teacher, id: result.assignment&.id) }
      end
    end
  end
end
