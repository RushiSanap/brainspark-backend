module Api
  module V1
    class BatchesController < ApplicationController
      STUDENT_COUNT_SQL = 'batches.*, (SELECT COUNT(*) FROM student_profiles sp INNER JOIN users u ON u.id = sp.user_id ' \
                          'WHERE sp.batch_id = batches.id AND u.active) AS student_count'.freeze

      before_action :require_staff!, only: %i[index show]
      before_action :require_admin!, except: %i[index show]
      before_action :set_batch, only: %i[update destroy]

      # GET /api/v1/batches?location_id=&grade_id=&course_id=&batch_type=&academic_year=&default_batch=&active=&q=&page=&per_page=
      def index
        render_page(filtered, BatchSerializer)
      end

      # A teacher may open only the batches they teach (403 for any other batch).
      def show
        batch = Batch.find(params.expect(:id))
        visible = current_user.visible_batch_ids
        raise CanCan::AccessDenied if visible && visible.exclude?(batch.id)

        render_data(load_batch(batch.id), BatchSerializer)
      end

      def create
        result = Organisation::SaveBatch.call(attrs: batch_params)
        audit!('batches.create', result.batch, changeset: result.changeset)
        render_data(load_batch(result.batch.id), BatchSerializer, status: :created)
      end

      def update
        reject_default!
        result = Organisation::SaveBatch.call(attrs: batch_params, batch: @batch)
        audit!('batches.update', @batch, changeset: result.changeset)
        render_data(load_batch(@batch.id), BatchSerializer)
      end

      # 409 when the batch has students, enrollment history or exam assignments; deactivate it (active: false) instead.
      def destroy
        reject_default!
        Organisation::DestroyGuard.call(record: @batch)
        audit!('batches.delete', @batch, changeset: { 'name' => [@batch.name, nil] })
        head :no_content
      end

      private

      # Teachers see only the batches they teach (User#visible_batch_ids); admins see all.
      def base_scope
        scope = Batch.joins(course: %i[location grade]).preload(:subjects, course: %i[location grade]).select(STUDENT_COUNT_SQL)
        visible = current_user.visible_batch_ids
        visible ? scope.where(id: visible) : scope
      end

      def filtered # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
        # batches of an inactive location are hidden from the lists (the Locations page still shows the location)
        scope = base_scope.where(locations: { active: true }).order(Arel.sql('lower(locations.name)'), 'grades.level', 'batches.id')
        scope = scope.where(courses: { location_id: params[:location_id] }) if params[:location_id].present?
        scope = scope.where(courses: { grade_id: params[:grade_id] }) if params[:grade_id].present?
        scope = scope.where(course_id: params[:course_id]) if params[:course_id].present?
        scope = scope.where(batch_type: params[:batch_type]) if params[:batch_type].present?
        scope = scope.where(academic_year: params[:academic_year]) if params[:academic_year].present?
        scope = scope.where(default_batch: ActiveModel::Type::Boolean.new.cast(params[:default_batch])) if params[:default_batch].present?
        scope = scope.where(active: ActiveModel::Type::Boolean.new.cast(params[:active])) if params[:active].present?
        scope = scope.where('batches.name ILIKE :q OR courses.name ILIKE :q', q: like(params[:q])) if params[:q].present?
        scope
      end

      # The hidden default batch of a class without batches is managed through the class settings.
      def reject_default!
        return unless @batch.default_batch

        raise UnprocessableError, 'This batch belongs to a class without batches. Change it from the class settings.'
      end

      def set_batch
        @batch = load_batch(params.expect(:id))
      end

      def load_batch(id)
        base_scope.find(id)
      end

      def batch_params
        params.permit(:course_id, :name, :batch_type, :academic_year, :active, :starts_on, :ends_on, subject_ids: []).to_h
      end

      def like(text)
        "%#{ActiveRecord::Base.sanitize_sql_like(text.to_s.strip)}%"
      end
    end
  end
end
