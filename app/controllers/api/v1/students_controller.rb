module Api
  module V1
    class StudentsController < ApplicationController
      before_action :require_staff!, only: %i[index facets]
      before_action :require_admin!, only: %i[move promote]

      # GET /api/v1/students?q=&batch_id=&course_id=&location_id=&grade_id=&batch_type=&active=&sort=&dir=&page=&per_page=
      # Admins see every student; teachers only students in their assigned batches.
      def index
        batch_ids = current_user.teacher? ? current_user.teacher_batches.pluck(:batch_id) : nil
        search = params.permit(:q, :batch_id, :course_id, :location_id, :grade_id, :batch_type, :active, :sort, :dir)
                       .to_h.merge(role: 'student')
        render_page(Users::Search.call(params: search, batch_ids: batch_ids), UserListSerializer)
      end

      # GET /api/v1/students/facets?q=&location_id=&grade_id=&batch_type=&batch_id=&active=
      # The values the student filters can offer: only those that have students, each narrowed by the other filters.
      # Filters take one value or several (comma separated). Teachers only count students of their own batches.
      def facets
        batch_ids = current_user.teacher? ? current_user.teacher_batches.pluck(:batch_id) : nil
        search = params.permit(:q, :batch_id, :course_id, :location_id, :grade_id, :batch_type, :active).to_h
        render json: { data: Users::StudentFacets.call(params: search, batch_ids: batch_ids) }
      end

      # POST /api/v1/students/move  { student_ids: [..], batch_id: }
      def move
        result = Users::MoveStudents.call(student_ids: params[:student_ids], to_batch_id: params[:batch_id], kind: 'move')
        respond_with_changes('students.move', result)
      end

      # POST /api/v1/students/promote  { from_batch_id:, to_batch_id:, student_ids: (optional subset) }
      def promote
        result = Users::MoveStudents.call(from_batch_id: params[:from_batch_id], to_batch_id: params[:to_batch_id],
                                          student_ids: params[:student_ids], kind: 'promote')
        respond_with_changes('students.promote', result)
      end

      private

      def respond_with_changes(action, result)
        result.changes.each do |change|
          audit!(action, change[:student], changeset: { 'student.batch_id' => [change[:from_batch_id], change[:to_batch_id]] })
        end
        batch = Batch.joins(course: %i[location grade]).preload(course: %i[location grade]).find(result.target_batch.id)
        render json: { data: { moved: result.changes.size, unchanged: result.unchanged, batch: BatchSerializer.new(batch).as_json,
                               student_ids: result.changes.map { |c| c[:student].id } } }
      end
    end
  end
end
