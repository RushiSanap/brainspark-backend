require 'csv'

module Api
  module V1
    # The bulk upload history: who uploaded what, with the sheet and the ZIP of images kept for download.
    # A teacher sees their own uploads, an admin everyone's (and may narrow to one person with user_id).
    class QuestionUploadsController < ApplicationController
      before_action :require_staff!
      before_action :load_upload, only: %i[sheet images report]

      STATUS_LABELS = { 'imported' => 'Awaiting review', 'draft' => 'Draft', 'ready' => 'Ready', 'needs_review' => 'Needs review',
                        'archived' => 'Archived' }.freeze

      # GET /question_uploads?tab=recent|history&user_id=&from=&to=&page=&per_page=
      def index
        scope = filtered(QuestionUpload.visible_to(current_user))
        rows = scope.includes(:user, sheet_attachment: :blob, images_zip_attachment: :blob).order(created_at: :desc, id: :desc)
        pagy, records = pagy(rows, limit: params[:per_page].presence&.to_i || 25, page: params[:page].presence&.to_i || 1)
        render json: { data: QuestionUploadSerializer.collection(records),
                       meta: { page: pagy.page, per_page: pagy.limit, total: pagy.count, pages: pagy.pages }.merge(week_counts) }
      end

      # GET /question_uploads/:id/sheet
      def sheet = send_file_of(@upload.sheet)

      # GET /question_uploads/:id/images
      def images = send_file_of(@upload.images_zip)

      # GET /question_uploads/:id/report -> CSV: what each row of the upload became
      def report
        send_data report_csv, type: 'text/csv', disposition: 'attachment', filename: "upload-#{@upload.token}-report.csv"
      end

      private

      def load_upload
        @upload = QuestionUpload.visible_to(current_user).find(params.expect(:id))
      end

      def filtered(scope)
        scope = scope.where(user_id: params[:user_id]) if params[:user_id].present? && current_user.admin?
        scope = scope.recent if params[:tab].to_s == 'recent'
        scope = scope.where(created_at: Time.zone.parse(params[:from])..) if params[:from].present?
        scope = scope.where(created_at: ..Time.zone.parse(params[:to]).end_of_day) if params[:to].present?
        scope
      rescue ArgumentError
        raise UnprocessableError, 'from and to must be dates.'
      end

      # past_week: uploads in the last 7 days; recent_to_review: those among them that still have questions to decide.
      def week_counts
        week = QuestionUpload.visible_to(current_user).recent
        params[:user_id].present? && current_user.admin? && (week = week.where(user_id: params[:user_id]))
        { past_week: week.count, recent_to_review: week.count { |upload| upload.awaiting_count.positive? } }
      end

      def send_file_of(attachment)
        raise ActiveRecord::RecordNotFound unless attachment.attached?

        send_data attachment.download, type: attachment.content_type, filename: attachment.filename.to_s, disposition: 'attachment'
      end

      def report_csv
        entries = @upload.result
        statuses = Question.where(id: entries.pluck('id', 'question_id').flatten.compact).pluck(:id, :status).to_h
        CSV.generate do |csv|
          csv << report_headers
          entries.each { |entry| csv << report_row(entry, statuses) }
        end
      end

      def report_headers
        return ['Sheet row', 'Question code', 'Topic', 'Image', 'Status now'] if @upload.kind_template?

        ['Screenshot no.', 'Question code', 'File', 'Status now']
      end

      def report_row(entry, statuses)
        id = entry['question_id'] || entry['id']
        status = STATUS_LABELS.fetch(statuses[id].to_s, 'Deleted')
        if @upload.kind_template?
          [entry['row'], entry['code'], entry['topic_path'], entry['image'], status]
        else
          [entry['sequence'], Question.where(id: id).pick(:code), entry['filename'], status]
        end
      end
    end
  end
end
