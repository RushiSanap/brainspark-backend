module Api
  module V1
    # Staff may read all target exams; students may read the active ones. Writes are admin only.
    class TargetExamsController < TaxonomyResourceController
      skip_before_action :require_staff!, only: %i[index show] # rubocop:disable Rails/LexicallyScopedActionFilter

      private

      def model_class = TargetExam
      def serializer_class = TargetExamSerializer

      def filter(scope)
        scope = scope.where(active: true) if current_user.student?
        scope = scope.where(active: true) if params[:active].present? && ActiveModel::Type::Boolean.new.cast(params[:active])
        scope
      end

      def permitted_attributes
        params.permit(:name, :position, :active).to_h
      end
    end
  end
end
