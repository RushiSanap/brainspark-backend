module Api
  module V1
    class TopicsController < TaxonomyResourceController
      private

      def teacher_scoped? = true
      def create_scope = Taxonomy::Access.scope_of(Topic.new(chapter: Chapter.find_by(id: params[:chapter_id])))

      def model_class = Topic
      def serializer_class = TopicSerializer
      def level = :topic
      def parent_keys = %w[chapter_id]

      def filter(scope)
        scope = scope.where(chapter_id: params[:chapter_id]) if params[:chapter_id].present?
        scope = scope.where(chapter_id: Chapter.where(section_id: params[:section_id]).select(:id)) if params[:section_id].present?
        scope
      end

      def permitted_attributes
        params.permit(:chapter_id, :name, :position).to_h
      end
    end
  end
end
