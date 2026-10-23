module Api
  module V1
    # Staff review of answer-key objections. Admin: all exams. Teacher: exams they created.
    class ObjectionsController < AnalyticsBaseController
      # GET /api/v1/exams/:exam_id/objections?status=pending|rejected|key_changed|multiple_accepted|dropped
      def index
        exam = load_exam!
        render json: { data: Objections::GroupedList.call(exam: exam, status: params[:status], batch_ids: people_batch_ids) }
      end

      # POST /api/v1/objections/:id/resolve
      #   { resolution: reject|change_key|accept_multiple|drop, note, correct_options: [], numeric_answer, numeric_min, numeric_max,
      #     dropped_mode: full_marks|excluded }
      def resolve
        objection = Objection.includes(exam_question: :exam).find(params.expect(:id))
        exam = access.exam!(objection.exam_question.exam_id)
        raise ConflictError, 'This objection has already been resolved.' unless objection.pending?

        outcome = Objections::ApplyResolution.call(exam_question: objection.exam_question, resolution: params.require(:resolution),
                                                   actor: current_user, note: params[:note], params: params)
        meta = audit_metadata(exam, outcome, objection_id: objection.id)
        audit!("objection.#{params[:resolution]}", objection.exam_question, changeset: outcome.changeset, metadata: meta)
        render json: { data: { objection: ObjectionAdminSerializer.new(objection.reload).as_json, **question_payload(outcome) } }
      end

      # POST /api/v1/exams/:exam_id/questions/:exam_question_id/key
      #   { resolution: change_key|accept_multiple|drop|reset, note, correct_options: [], numeric_*, dropped_mode }
      def key
        exam = load_exam!
        question = exam.exam_questions.find(params.expect(:exam_question_id))
        outcome = Objections::ApplyResolution.call(exam_question: question, resolution: params.require(:resolution), actor: current_user,
                                                   note: params[:note], params: params, allowed: %w[change_key accept_multiple drop reset])
        audit!("exam_question.key_#{params[:resolution]}", question, changeset: outcome.changeset,
                                                                     metadata: audit_metadata(exam, outcome))
        render json: { data: question_payload(outcome) }
      end

      private

      def key_json(key)
        { correct_options: key[:correct_options], numeric_answer: key[:numeric_answer]&.to_f, numeric_min: key[:numeric_min]&.to_f,
          numeric_max: key[:numeric_max]&.to_f }
      end

      def audit_metadata(exam, outcome, **extra)
        { exam_id: exam.id, note: params[:note], resolved_objection_ids: outcome.resolved_objections.map(&:id), **extra }
      end

      def question_payload(outcome)
        eq = outcome.exam_question.reload
        { exam_question: { id: eq.id, key_override: eq.key_override, dropped_mode: eq.dropped_mode, key: key_json(eq.effective_key) },
          resolved_objection_ids: outcome.resolved_objections.map(&:id), reevaluated: outcome.reevaluated }
      end
    end
  end
end
