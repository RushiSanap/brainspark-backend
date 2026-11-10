module Api
  module V1
    # Downloads of questions (spreadsheet + images in the upload template format, or PDF as students see them) and their history.
    # A teacher sees their own downloads, an admin everyone's (and may narrow to one person with user_id).
    class QuestionDownloadsController < ApplicationController
      before_action :require_staff!
      before_action :load_download, only: %i[file retry]

      # GET /question_downloads?user_id=&page=&per_page=
      def index
        scope = QuestionDownload.visible_to(current_user)
        scope = scope.where(user_id: params[:user_id]) if params[:user_id].present? && current_user.admin?
        pagy, records = pagy(scope.includes(:user).order(created_at: :desc, id: :desc),
                             limit: params[:per_page].presence&.to_i || 25, page: params[:page].presence&.to_i || 1)
        render json: { data: QuestionDownloadSerializer.collection(records),
                       meta: { page: pagy.page, per_page: pagy.limit, total: pagy.count, pages: pagy.pages } }
      end

      # POST /question_downloads { kind: 'template'|'pdf', include_answer_key: (PDF only, default true), filters: { ...page filters } }
      def create
        key = ActiveModel::Type::Boolean.new.cast(params.fetch(:include_answer_key, true))
        download = Questions::DownloadRequest.call(user: current_user, kind: params[:kind], filters: params[:filters] || {},
                                                   include_answer_key: key)
        audit!('question.download_requested', download,
               metadata: { kind: download.kind, count: download.question_count, summary: download.summary })
        render json: { data: QuestionDownloadSerializer.new(download).as_json }, status: :created
      end

      # GET /question_downloads/:id/file
      def file
        raise ActiveRecord::RecordNotFound unless @download.ready? && @download.file.attached?

        send_data @download.file.download, type: @download.file.content_type, filename: @download.filename, disposition: 'attachment'
      end

      # POST /question_downloads/:id/retry (a failed or expired download: make it again from the same filters)
      def retry
        raise ConflictError, 'This download is not failed or expired.' unless @download.failed? || @download.expired?

        @download.update!(status: 'preparing', error: nil, expires_at: nil)
        QuestionDownloadJob.perform_later(@download.id)
        render json: { data: QuestionDownloadSerializer.new(@download).as_json }
      end

      private

      def load_download
        @download = QuestionDownload.visible_to(current_user).find(params.expect(:id))
      end
    end
  end
end
