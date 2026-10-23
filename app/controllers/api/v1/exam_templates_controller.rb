module Api
  module V1
    class ExamTemplatesController < ExamsBaseController
      # GET /api/v1/exam_templates - built-in templates first, then saved ones
      def index
        saved = ExamTemplate.includes(:creator).order(:name, :id)
        data = (Exams::BuiltinTemplates.all + saved).map { |t| ExamTemplateSerializer.new(t).as_json }
        render json: { data: data }
      end

      # POST /api/v1/exam_templates { exam_id, name } - saves the pattern of an exam
      def create
        exam = access.authorize!(Exam.find(params.require(:exam_id)))
        template = Exams::SaveTemplate.call(user: current_user, exam: exam, name: params.require(:name))
        audit!('exam_template.created', template, changeset: { name: template.name, exam_id: exam.id })
        render_data(template, ExamTemplateSerializer, status: :created)
      end

      # PATCH /api/v1/exam_templates/:id { name, config }
      def update
        template = manageable_template
        attrs = {}
        attrs[:name] = params[:name] if params.key?(:name)
        config = params[:config]
        attrs[:config] = config.to_unsafe_h if config.respond_to?(:to_unsafe_h)
        template.update!(attrs)
        audit!('exam_template.updated', template, changeset: template.saved_changes.except('updated_at'))
        render_data(template, ExamTemplateSerializer)
      end

      # DELETE /api/v1/exam_templates/:id
      def destroy
        template = manageable_template
        template.destroy!
        audit!('exam_template.deleted', template, changeset: { name: template.name })
        head :no_content
      end

      private

      def manageable_template
        template = ExamTemplate.find(params.expect(:id))
        raise CanCan::AccessDenied unless access.template_manageable?(template)

        template
      end
    end
  end
end
