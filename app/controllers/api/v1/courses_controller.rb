module Api
  module V1
    # "Classes": a class (grade) offered at a location, with its batch settings and batches. Served at /api/v1/classes.
    class CoursesController < ApplicationController
      PRELOADS = [:location, :grade, :subjects, { batches: :subjects }].freeze

      before_action :require_staff!, only: %i[index show]
      before_action :require_admin!, except: %i[index show]
      before_action :set_course, only: %i[show update destroy]

      # GET /api/v1/classes?location_id=&grade_id=&active=&q=  (inactive locations excluded)
      def index # rubocop:disable Metrics/AbcSize
        # classes of an inactive location are hidden from the lists (the Locations page still shows the location)
        scope = Course.joins(:location, :grade).where(locations: { active: true }).preload(*PRELOADS)
                      .order(Arel.sql('lower(locations.name)'), 'grades.level')
        scope = scope.where(location_id: params[:location_id]) if params[:location_id].present?
        scope = scope.where(grade_id: params[:grade_id]) if params[:grade_id].present?
        scope = scope.where(active: ActiveModel::Type::Boolean.new.cast(params[:active])) if params[:active].present?
        if params[:q].present?
          scope = scope.where('courses.name ILIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(params[:q].to_s.strip)}%")
        end
        scope = scope.where(id: Batch.where(id: visible_batch_ids).select(:course_id)) if visible_batch_ids
        render json: { data: CourseSerializer.collection(scope, student_counts: student_counts, visible_batch_ids: visible_batch_ids) }
      end

      def show
        raise CanCan::AccessDenied if visible_batch_ids && @course.batches.none? { |b| visible_batch_ids.include?(b.id) }

        render json: { data: CourseSerializer.new(@course, student_counts: student_counts, visible_batch_ids: visible_batch_ids).as_json }
      end

      def create
        result = Organisation::SaveCourse.call(attrs: course_params)
        audit!('courses.create', result.course, changeset: result.changeset)
        render json: { data: CourseSerializer.new(load_course(result.course.id), student_counts: student_counts).as_json }, status: :created
      end

      def update
        result = Organisation::SaveCourse.call(attrs: course_params, course: @course)
        audit!('courses.update', @course, changeset: result.changeset)
        render json: { data: CourseSerializer.new(load_course(@course.id), student_counts: student_counts).as_json }
      end

      # 409 when the class still has batches or students; deactivate it (active: false) instead.
      def destroy
        Organisation::DestroyGuard.call(record: @course)
        audit!('courses.delete', @course, changeset: { 'name' => [@course.name, nil] })
        head :no_content
      end

      private

      def set_course
        @course = load_course(params.expect(:id))
      end

      def load_course(id)
        Course.preload(*PRELOADS).find(id)
      end

      # A teacher sees only the batches they teach, and the classes that hold them (User#visible_batch_ids); admins see all.
      def visible_batch_ids
        current_user.visible_batch_ids
      end

      def student_counts
        StudentProfile.joins(:user).where(users: { active: true }).group(:batch_id).count
      end

      def course_params
        params.permit(:name, :description, :active, :location_id, :grade_id, :has_batches, :has_batch_types,
                      batch_types: [], batch_names: [], subject_ids: []).to_h
      end
    end
  end
end
