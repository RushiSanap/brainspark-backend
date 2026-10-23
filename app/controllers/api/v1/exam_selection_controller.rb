module Api
  module V1
    class ExamSelectionController < ExamsBaseController
      # POST /api/v1/exams/:exam_id/selection/pool_preview { selections: [...] | selection: {...} }
      def pool_preview
        parts = Exams::Selection::PoolPreview.call(exam: load_exam, user: current_user, selections: selections,
                                                   keep_existing_random: keep_random?)
        render json: { data: { parts: parts } }
      end

      # POST /api/v1/exams/:exam_id/selection/generate
      def generate
        results = Exams::Selection::Generate.call(exam: load_exam, user: current_user, selections: selections,
                                                  keep_existing_random: keep_random?)
        audit!('exam.questions_generated', load_exam, changeset: { parts: audit_parts(results, :created) })
        render json: { data: { parts: results.map { |r| generated(r) } } }, status: :created
      end

      # POST /api/v1/exams/:id/selection/regenerate { part_ids?: [] }
      def regenerate
        results = Exams::Selection::Regenerate.call(exam: load_exam, user: current_user, part_ids: params[:part_ids])
        audit!('exam.questions_regenerated', load_exam, changeset: { parts: audit_parts(results, :regenerated) })
        render json: { data: { parts: results.map { |r| regenerated(r) } } }
      end

      # GET /api/v1/exams/:exam_id/selection/summary
      def summary
        render json: { data: Exams::Selection::Summary.call(exam: load_exam) }
      end

      private

      def selections
        body = raw_params
        list = body[:selections].presence || [body[:selection].presence].compact
        raise ActionController::ParameterMissing, :selections if list.blank?

        list
      end

      def keep_random?
        ActiveModel::Type::Boolean.new.cast(params[:keep_existing_random]) || false
      end

      # [{ part_id:, created: n }] for the audit trail; `field` is a count attribute or the size of a list on the result.
      def audit_parts(results, field)
        results.map do |r|
          value = r.public_send(field)
          { part_id: r.part.id, field => value.respond_to?(:size) ? value.size : value }
        end
      end

      def question_rows(exam_questions)
        exam_questions.map { |eq| { exam_question_id: eq.id, question_id: eq.question_id, position: eq.position, rule_key: eq.rule_key } }
      end

      def regenerated(result)
        { part_id: result.part.id, regenerated: result.regenerated, unchanged: result.unchanged, kept_locked: result.kept_locked,
          kept_manual: result.kept_manual, questions: question_rows(result.questions) }
      end

      def generated(result)
        {
          part_id: result.part.id, requested: result.spec[:count], existing_kept: result.existing_count, generated: result.created.size,
          replaced_unlocked: result.removed.size, shortages: result.result.shortages,
          questions: question_rows(result.created),
          cells: result.plan.cells.map { |c| c.to_h(result.taxonomy) }, warnings: result.plan.warnings
        }
      end
    end
  end
end
