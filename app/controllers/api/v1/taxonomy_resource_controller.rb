module Api
  module V1
    # Shared CRUD for subjects, sections, chapters, topics (and target exams). Subclasses configure:
    #   model_class, serializer_class, level (for counts; nil to skip), permitted_attributes, filter(scope)
    class TaxonomyResourceController < ApplicationController
      before_action :require_staff!
      before_action :load_record, only: %i[show update destroy archive unarchive]
      before_action :authorize_write!, except: %i[index show]

      def index
        scope = filter(model_class.all)
        scope = scope.where(archived_at: nil) if archivable? && !include_archived?
        scope = scope.reorder(:position, :id)
        render json: { data: serialize_list(scope.to_a) }
      end

      def show
        render json: { data: serialize_one(@record) }
      end

      def create
        record = Taxonomy::Save.call(record: model_class.new, attributes: permitted_attributes, grade_ids: grade_ids)
        audit!("#{audit_name}.created", record, changeset: record.saved_changes)
        render json: { data: serialize_one(record) }, status: :created
      end

      def update
        record = Taxonomy::Save.call(record: @record, attributes: permitted_attributes.except(*parent_keys), grade_ids: grade_ids)
        audit!("#{audit_name}.updated", record, changeset: record.saved_changes)
        render json: { data: serialize_one(record) }
      end

      def destroy
        Taxonomy::Destroyer.call(@record)
        audit!("#{audit_name}.deleted", @record, metadata: { name: @record.name })
        head :no_content
      end

      def archive
        Taxonomy::Archiver.call(@record, archive: true)
        audit!("#{audit_name}.archived", @record)
        render json: { data: serialize_one(@record) }
      end

      def unarchive
        Taxonomy::Archiver.call(@record, archive: false)
        audit!("#{audit_name}.unarchived", @record)
        render json: { data: serialize_one(@record) }
      end

      # POST reorder { ids: [3, 1, 2] }
      def reorder
        records = Taxonomy::Reorder.call(model: model_class, ids: Array(params.require(:ids)))
        audit!("#{audit_name}.reordered", nil, metadata: { ids: records.map(&:id) })
        render json: { data: serialize_list(records) }
      end

      private

      # Admins change everything. A teacher may change only sections, chapters and topics (`teacher_scoped?`) inside the
      # subjects and classes they are assigned to (`Taxonomy::Access`); subjects and target exams are admin only.
      def authorize_write!
        return if current_user.admin?
        raise CanCan::AccessDenied unless teacher_scoped?

        scopes = write_scopes
        raise CanCan::AccessDenied if scopes.empty? || scopes.any?(&:nil?)

        scopes.each { |subject_id, grade_id| taxonomy_access.assert!(subject_id, grade_id) }
      end

      def taxonomy_access
        @taxonomy_access ||= Taxonomy::Access.new(current_user)
      end

      def teacher_scoped? = false

      # The (subject, class) pairs a write touches: from the parent for create, the records for reorder, the record otherwise.
      def write_scopes
        case action_name
        when 'create' then [create_scope]
        when 'reorder' then model_class.unscoped.where(id: Array(params[:ids])).map { |r| Taxonomy::Access.scope_of(r) }.uniq
        else [Taxonomy::Access.scope_of(@record)]
        end
      end

      def create_scope = nil

      def load_record
        @record = model_class.find(params.expect(:id))
      end

      def include_archived?
        ActiveModel::Type::Boolean.new.cast(params[:include_archived]) || false
      end

      def archivable? = model_class.column_names.include?('archived_at')
      def audit_name = model_class.model_name.singular
      def filter(scope) = scope
      def parent_keys = []
      def grade_ids = nil
      def level = nil

      def counts
        level ? Taxonomy::Counts.for(level) : nil
      end

      def serialize_one(record)
        serialize_list([record]).first
      end

      def serialize_list(records)
        serializer_class.collection(records, **serializer_options(records))
      end

      def serializer_options(_records)
        { counts: counts }.compact
      end
    end
  end
end
