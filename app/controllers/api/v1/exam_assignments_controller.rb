module Api
  module V1
    class ExamAssignmentsController < ExamsBaseController
      # GET /api/v1/exams/:id/assignments
      def show
        render json: { data: ExamAssignmentsSerializer.new(load_exam).as_json }
      end

      # PUT /api/v1/exams/:id/assignments { grade_ids, batch_ids, student_ids, location_ids }
      def update
        exam = load_exam
        Exams::SetAssignments.call(exam: exam, user: current_user,
                                   params: params.permit(grade_ids: [], batch_ids: [], student_ids: [], location_ids: []).to_h)
        audit!('exam.assignments_changed', exam, changeset: ExamAssignmentsSerializer.new(exam.reload).as_json.except(:rows))
        render json: { data: ExamAssignmentsSerializer.new(exam).as_json.merge(roster_size: roster_size(exam)) }
      end

      # GET /api/v1/exams/:id/roster?q=&batch_id=&page=&per_page=
      def roster
        exam = load_exam
        via = Exams::ResolveRoster.call(exam: exam, batch_ids: access.batch_ids)
        rows = exam.exam_students.index_by(&:student_id)
        ids = exam.draft? ? via.keys : rows.keys
        users = roster_users(ids)
        pagy, records = paginate(users)
        render json: { data: records.map { |u| ExamRosterEntrySerializer.new(u, via: via, rows: rows).as_json }, meta: page_meta(pagy) }
      end

      private

      def roster_size(exam)
        exam.draft? ? Exams::ResolveRoster.call(exam: exam).size : exam.exam_students.count
      end

      def roster_users(ids)
        users = User.where(id: ids).includes(student_profile: { batch: { course: %i[grade location] } }).order(:name, :id)
        users = users.joins(:student_profile).where(student_profiles: { batch_id: access.batch_ids }) if access.batch_ids
        users = users.joins(:student_profile).where(student_profiles: { batch_id: params[:batch_id] }) if params[:batch_id].present?
        if params[:q].present?
          users = users.where('users.name ILIKE :q OR users.username ILIKE :q',
                              q: "%#{User.sanitize_sql_like(params[:q].to_s.strip)}%")
        end
        users
      end
    end
  end
end
