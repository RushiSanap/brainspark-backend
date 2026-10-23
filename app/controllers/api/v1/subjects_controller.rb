module Api
  module V1
    class SubjectsController < TaxonomyResourceController
      # a teacher may copy a syllabus into a class they manage; the check is in the action
      skip_before_action :authorize_write!, only: :copy_class

      # POST /api/v1/subjects/:id/copy_class { from_grade_id:, to_grade_id: }
      # Copies the sections, chapters and topics of one class to another class of the subject (never questions).
      def copy_class
        subject = Subject.find(params.expect(:id))
        taxonomy_access.assert!(subject.id, params.require(:to_grade_id))
        result = Taxonomy::CopyClass.call(subject: subject, from_grade_id: params.require(:from_grade_id),
                                          to_grade_id: params.require(:to_grade_id))
        audit!('subject.class_copied', subject,
               metadata: { from_grade_id: params[:from_grade_id], to_grade_id: params[:to_grade_id], **result.to_h })
        render json: { data: result.to_h }
      end

      private

      def model_class = Subject
      def serializer_class = SubjectSerializer
      def level = :subject

      def filter(scope)
        params[:grade_id].present? ? scope.taught_in(params[:grade_id]) : scope
      end

      def grade_ids
        params.key?(:grade_ids) ? Array(params[:grade_ids]) : nil
      end

      def permitted_attributes
        params.permit(:name, :position).to_h
      end

      def serializer_options(records)
        super.merge(grade_ids_by_subject: Taxonomy::Tree.grade_ids_by_subject(records.map(&:id)))
      end
    end
  end
end
