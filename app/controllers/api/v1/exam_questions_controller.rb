module Api
  module V1
    class ExamQuestionsController < ExamsBaseController
      # GET /api/v1/exams/:exam_id/questions
      def index
        exam = load_exam
        Exams::RefreshVersions.call(exam: exam) if exam.draft?
        rows = review_scope(exam)
        rows = rows.where(exam_part_id: params[:part_id]) if params[:part_id].present?
        render json: { data: rows.map { |eq| ExamQuestionSerializer.new(eq).as_json }, meta: { total: rows.size } }
      end

      # POST /api/v1/exams/:exam_id/questions { part_id, question_ids: [] }
      def create
        created = Exams::AddQuestions.call(exam: load_exam, user: current_user, part_id: params.require(:part_id),
                                           question_ids: params.require(:question_ids))
        audit!('exam.questions_added', load_exam, changeset: { part_id: params[:part_id], question_ids: created.map(&:question_id) })
        render_list(created.map(&:id), status: :created)
      end

      # PATCH /api/v1/exams/:exam_id/questions/:id { marks, negative_marks, reset }
      def update
        eq = Exams::UpdateQuestion.call(exam: load_exam, user: current_user, exam_question_id: params[:id],
                                        attrs: params.permit(:marks, :negative_marks, :reset).to_h)
        audit!('exam.question_marks_changed', load_exam,
               changeset: { exam_question_id: eq.id, marks: eq.marks.to_f, negative_marks: eq.negative_marks.to_f })
        render_item(eq.id)
      end

      # DELETE /api/v1/exams/:exam_id/questions/:id
      def destroy
        eq = Exams::RemoveQuestion.call(exam: load_exam, user: current_user, exam_question_id: params[:id])
        audit!('exam.question_removed', load_exam, changeset: { exam_question_id: eq.id, question_id: eq.question_id })
        head :no_content
      end

      # PATCH /api/v1/exams/:exam_id/questions/reorder { ids: [], moves: [{ id, part_id }] }
      def reorder
        rows = Exams::ReorderQuestions.call(exam: load_exam, user: current_user, ids: params.require(:ids),
                                            moves: params[:moves].presence || [])
        audit!('exam.questions_reordered', load_exam, changeset: { ids: params[:ids] })
        render json: { data: rows.map { |eq| { exam_question_id: eq.id, position: eq.position, part_id: eq.exam_part_id } } }
      end

      # POST /api/v1/exams/:exam_id/questions/:id/lock | unlock
      def lock
        toggle(true)
      end

      def unlock
        toggle(false)
      end

      # POST /api/v1/exams/:exam_id/questions/:id/replace { mode: random|manual, question_id? }
      def replace
        eq = Exams::Selection::Replace.call(exam: load_exam, user: current_user, exam_question_id: params[:id],
                                            mode: params.require(:mode), question_id: params[:question_id])
        audit!('exam.question_replaced', load_exam,
               changeset: { exam_question_id: eq.id, mode: params[:mode], question_id: eq.question_id })
        render_item(eq.id)
      end

      # PUT /api/v1/exams/:exam_id/questions/:id/key { correct_options | numeric_answer/numeric_min/numeric_max, also_update_question }
      def key
        eq = Exams::OverrideKey.call(exam: load_exam, user: current_user, exam_question_id: params[:id],
                                     also_update_question: params[:also_update_question],
                                     key: params.permit(:numeric_answer, :numeric_min, :numeric_max, correct_options: []).to_h)
        audit!('exam.answer_key_overridden', load_exam,
               changeset: { exam_question_id: eq.id, key_override: eq.key_override, also_update_question: params[:also_update_question] })
        render_item(eq.id)
      end

      private

      def toggle(locked)
        eq = Exams::UpdateQuestion.call(exam: load_exam, user: current_user, exam_question_id: params[:id], lock: locked)
        audit!(locked ? 'exam.question_locked' : 'exam.question_unlocked', load_exam, changeset: { exam_question_id: eq.id })
        render_item(eq.id)
      end

      def review_scope(exam)
        exam.exam_questions.reorder(:position, :id).includes(
          :exam_part,
          question: %i[subject section chapter topic],
          question_version: [{ options: { image_attachment: :blob } }, { question_image_attachment: :blob },
                             { solution_image_attachment: :blob }, { reference_images_attachments: :blob }, :question]
        )
      end

      def render_item(id)
        render json: { data: ExamQuestionSerializer.new(review_scope(load_exam).find(id)).as_json }
      end

      def render_list(ids, status: :ok)
        rows = review_scope(load_exam).where(id: ids).to_a
        render json: { data: rows.map { |eq| ExamQuestionSerializer.new(eq).as_json } }, status: status
      end
    end
  end
end
