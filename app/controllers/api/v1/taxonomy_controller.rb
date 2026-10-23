module Api
  module V1
    class TaxonomyController < ApplicationController
      before_action :require_staff!

      # GET /api/v1/taxonomy/tree?include_archived=true&grade_id=11 (grade_id keeps one class: its subjects and sections)
      def tree
        result = Taxonomy::Tree.call(include_archived: ActiveModel::Type::Boolean.new.cast(params[:include_archived]) || false, grade_id: params[:grade_id])
        editable = current_user.admin? ? nil : current_user.teacher_subjects.pluck(:subject_id)
        render json: { data: TaxonomySerializer.new(result, editable_subject_ids: editable, access: Taxonomy::Access.new(current_user)).as_json }
      end
    end
  end
end
