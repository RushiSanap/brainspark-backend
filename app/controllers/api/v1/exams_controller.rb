module Api
  module V1
    class ExamsController < ExamsBaseController
      SORTS = %w[created_at updated_at title window_start_at total_questions].freeze
      PART_FIELDS = %i[id name subject_id question_count duration_minutes shares_timer position marks_per_question negative_marks].freeze

      # GET /api/v1/exams
      def index
        pagy, records = paginate(filtered.includes(:creator, :target_exam))
        stats = Exams::Stats.call(records)
        render json: { data: records.map { |e| ExamSerializer.new(e, stats: stats[e.id]).as_json }, meta: page_meta(pagy) }
      end

      # GET /api/v1/exams/:id
      def show
        render_exam(load_exam)
      end

      # POST /api/v1/exams
      def create
        exam = Exams::Create.call(user: current_user, attrs: exam_params, parts: parts_param, template: template_param,
                                  subject_id: params[:subject_id], grade_ids: grade_ids_param)
        audit!('exam.created', exam, changeset: { title: exam.title, category: exam.category, template: params[:template_id] })
        render_exam(exam, status: :created)
      end

      # PATCH /api/v1/exams/:id
      def update
        exam = Exams::Update.call(exam: load_exam, user: current_user, attrs: exam_params, grade_ids: grade_ids_param,
                                  remove_outside: ActiveModel::Type::Boolean.new.cast(params[:remove_outside_scope]) || false)
        audit!('exam.updated', exam, changeset: exam.saved_changes.except('updated_at'))
        render_exam(exam)
      end

      # DELETE /api/v1/exams/:id
      def destroy
        exam = Exams::Destroy.call(exam: load_exam, user: current_user)
        audit!('exam.deleted', exam, changeset: { title: exam.title })
        head :no_content
      end

      # PUT /api/v1/exams/:id/parts
      def parts
        raise ActionController::ParameterMissing, :parts unless params[:parts].is_a?(Array)

        parts = Exams::ReplaceParts.call(exam: load_exam, user: current_user, parts: parts_param)
        audit!('exam.parts_replaced', load_exam, changeset: { parts: parts.map { |p| p.slice(:id, :name, :subject_id, :question_count) } })
        render_exam(load_exam)
      end

      # POST /api/v1/exams/:id/clone
      def clone
        copy = Exams::Clone.call(exam: load_exam, user: current_user, title: params[:title],
                                 include_questions: params[:include_questions].nil? || ActiveModel::Type::Boolean.new.cast(params[:include_questions]))
        audit!('exam.cloned', copy, changeset: { source_exam_id: load_exam.id })
        render_exam(copy, status: :created)
      end

      # POST /api/v1/exams/:id/cancel
      def cancel
        exam = Exams::Cancel.call(exam: load_exam, user: current_user, reason: params[:reason])
        audit!('exam.cancelled', exam, changeset: { reason: params[:reason] })
        render_exam(exam)
      end

      # POST /api/v1/exams/:id/publish
      def publish
        exam = Exams::Publish.call(exam: load_exam, user: current_user)
        audit!('exam.published', exam, changeset: { published_at: exam.published_at, window_start_at: exam.window_start_at })
        render_exam(exam)
      end

      # POST /api/v1/exams/:id/unpublish
      def unpublish
        exam = Exams::Unpublish.call(exam: load_exam, user: current_user)
        audit!('exam.unpublished', exam)
        render_exam(exam)
      end

      # GET /api/v1/exams/:id/validation
      def validation
        report = Exams::Validate.call(exam: load_exam)
        render json: { data: report.summary.merge(checks: report.checks) }
      end

      private

      def filtered # rubocop:disable Metrics/AbcSize
        scope = access.visible_exams(Exam.all)
        scope = scope.where(creator_id: current_user.id) if ActiveModel::Type::Boolean.new.cast(params[:mine])
        scope = scope.where(status: params[:status]) if params[:status].present?
        scope = scope.in_phase(params[:phase]) if params[:phase].present?
        scope = scope.where(category: params[:category]) if params[:category].present?
        scope = scope.where(target_exam_id: params[:target_exam_id]) if params[:target_exam_id].present?
        scope = scope.where('exams.title ILIKE ?', "%#{Exam.sanitize_sql_like(params[:q].to_s.strip)}%") if params[:q].present?
        scope = date_range(scope)
        scope.order(sort_clause)
      end

      def date_range(scope)
        from = params[:from].presence && Time.zone.parse(params[:from].to_s)
        to = params[:to].presence && Time.zone.parse(params[:to].to_s)
        to = to.end_of_day if to && params[:to].to_s.length <= 10
        scope = scope.where(exams: { window_start_at: from.. }) if from
        scope = scope.where(exams: { window_start_at: ..to }) if to
        scope
      end

      def sort_clause
        field = SORTS.include?(params[:sort]) ? params[:sort] : 'created_at'
        dir = params[:dir].to_s.downcase == 'asc' ? :asc : :desc
        { field.to_sym => dir, id: dir }
      end

      # the classes of the exam when the request names them (an empty list clears them)
      def grade_ids_param
        params.key?(:grade_ids) ? Array(params[:grade_ids]).compact_blank : nil
      end

      def exam_params
        params.permit(*Exams::Attributes.permitted(current_user)).to_h
      end

      def parts_param
        return nil unless params[:parts].is_a?(Array)

        params.permit(parts: PART_FIELDS)[:parts]
      end

      def template_param
        template_id = params[:template_id].to_s
        return nil if template_id.blank?

        builtin = Exams::BuiltinTemplates.find(template_id)
        return builtin if builtin

        saved = ExamTemplate.find_by(id: template_id) or raise ActiveRecord::RecordNotFound, 'Template not found'
        { id: saved.id, config: saved.config }
      end
    end
  end
end
