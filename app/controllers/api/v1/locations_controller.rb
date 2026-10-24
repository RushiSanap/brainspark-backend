module Api
  module V1
    class LocationsController < ApplicationController
      before_action :require_staff!, only: %i[index show]
      before_action :require_admin!, except: %i[index show]
      before_action :set_location, only: %i[show update destroy]

      # GET /api/v1/locations?active=&q=
      def index # rubocop:disable Metrics/AbcSize
        scope = Location.order(Arel.sql('lower(locations.name)'))
        scope = scope.where(active: ActiveModel::Type::Boolean.new.cast(params[:active])) if params[:active].present?
        if params[:q].present?
          scope = scope.where('locations.name ILIKE :q OR locations.city ILIKE :q OR locations.code ILIKE :q',
                              q: like(params[:q]))
        end
        scope = scope.preload(:courses, location_grades: :grade)
        classes = Course.group(:location_id).count
        batches = Batch.joins(:course).where(default_batch: false).group('courses.location_id').count
        students = StudentProfile.joins(:user, batch: :course).where(users: { active: true }).group('courses.location_id').count
        data = scope.map do |l|
          counts = { class_count: classes.fetch(l.id, 0), batch_count: batches.fetch(l.id, 0), student_count: students.fetch(l.id, 0) }
          LocationSerializer.new(l, counts: counts).as_json
        end
        render json: { data: data }
      end

      def show
        render_data(@location, LocationSerializer)
      end

      def create
        result = Organisation::SaveLocation.call(attrs: location_params)
        audit!('locations.create', result.location, changeset: result.changeset)
        render_data(result.location, LocationSerializer, status: :created)
      end

      def update
        result = Organisation::SaveLocation.call(attrs: location_params, location: @location)
        audit!('locations.update', @location, changeset: result.changeset)
        render_data(result.location, LocationSerializer)
      end

      # 409 when a class of the location still has batches or students; deactivate it (active: false) instead.
      def destroy
        Organisation::DestroyGuard.call(record: @location)
        audit!('locations.delete', @location, changeset: { 'name' => [@location.name, nil] })
        head :no_content
      end

      private

      def set_location
        @location = Location.preload(:courses, location_grades: :grade).find(params.expect(:id))
      end

      def location_params
        params.permit(:name, :code, :city, :address, :active, grade_ids: []).to_h
      end

      def like(text)
        "%#{ActiveRecord::Base.sanitize_sql_like(text.to_s.strip)}%"
      end
    end
  end
end
