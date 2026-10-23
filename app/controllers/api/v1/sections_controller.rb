module Api
  module V1
    class SectionsController < TaxonomyResourceController
      private

      def teacher_scoped? = true
      def create_scope = [params[:subject_id].to_i, params[:grade_id].to_i]

      def model_class = Section
      def serializer_class = SectionSerializer
      def level = :section
      def parent_keys = %w[subject_id grade_id]

      def filter(scope)
        scope = scope.includes(:grade)
        scope = scope.where(subject_id: params[:subject_id]) if params[:subject_id].present?
        scope = scope.where(grade_id: params[:grade_id]) if params[:grade_id].present?
        scope
      end

      def permitted_attributes
        params.permit(:subject_id, :grade_id, :name, :position).to_h
      end
    end
  end
end
