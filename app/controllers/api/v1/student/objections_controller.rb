module Api
  module V1
    module Student
      class ObjectionsController < BaseController
        # POST /student/results/:exam_id/objections  { exam_question_id, reason }
        def create
          objection = ::Student::RaiseObjection.call(student: current_user, exam_id: params[:exam_id],
                                                     exam_question_id: params.require(:exam_question_id), reason: params[:reason])
          render json: { data: { id: objection.id, exam_question_id: objection.exam_question_id, status: objection.status,
                                 reason: objection.reason, created_at: objection.created_at.iso8601 } }, status: :created
        end
      end
    end
  end
end
