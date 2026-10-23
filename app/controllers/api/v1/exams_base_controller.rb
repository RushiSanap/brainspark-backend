module Api
  module V1
    # Shared plumbing for the exam builder controllers: staff only, exam lookup with ownership check, error rendering.
    class ExamsBaseController < ApplicationController
      before_action :require_staff!

      rescue_from Exams::PublishBlocked do |e|
        render json: { errors: e.errors, code: 'validation_failed', checks: e.report.checks }, status: :unprocessable_content
      end

      rescue_from Exams::Selection::InsufficientPool do |e|
        render json: { errors: e.errors, code: 'insufficient_pool', shortages: e.shortages }, status: :unprocessable_content
      end

      protected

      def access
        @access ||= Exams::Access.new(current_user)
      end

      # Finds the exam and checks the caller may manage it (admin, or the teacher who created it).
      def load_exam
        @load_exam ||= access.authorize!(Exam.find(params[:exam_id] || params[:id]))
      end

      def render_exam(exam, status: :ok)
        render_data(exam.reload, ExamDetailSerializer, status: status)
      end

      def paginate(relation)
        pagy(relation, limit: params[:per_page].presence&.to_i || Pagy::DEFAULT[:limit], page: params[:page].presence&.to_i || 1)
      end

      def page_meta(pagy)
        { page: pagy.page, per_page: pagy.limit, total: pagy.count, pages: pagy.pages }
      end

      def raw_params
        params.to_unsafe_h.with_indifferent_access
      end
    end
  end
end
