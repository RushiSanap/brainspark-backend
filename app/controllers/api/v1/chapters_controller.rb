module Api
  module V1
    class ChaptersController < TaxonomyResourceController
      private

      def teacher_scoped? = true
      def create_scope = Taxonomy::Access.scope_of(Section.find_by(id: params[:section_id]))

      def model_class = Chapter
      def serializer_class = ChapterSerializer
      def level = :chapter
      def parent_keys = %w[section_id]

      def filter(scope)
        scope = scope.where(section_id: params[:section_id]) if params[:section_id].present?
        scope = scope.where(section_id: Section.where(subject_id: params[:subject_id]).select(:id)) if params[:subject_id].present?
        scope = scope.where(section_id: Section.where(grade_id: params[:grade_id]).select(:id)) if params[:grade_id].present?
        scope
      end

      def permitted_attributes
        params.permit(:section_id, :name, :position).to_h
      end
    end
  end
end
