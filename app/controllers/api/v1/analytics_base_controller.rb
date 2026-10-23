module Api
  module V1
    # Shared plumbing for the staff analytics endpoints (admin: everything, teacher: own exams, student: 403).
    class AnalyticsBaseController < ApplicationController
      before_action :require_staff!

      private

      def access
        @access ||= Analytics::Access.new(current_user)
      end

      def load_exam!
        @exam = access.exam!(params[:exam_id])
      end

      def filters
        @filters ||= Analytics::Filters.from_params(params)
      end

      # nil for admins; a teacher's batch ids otherwise (restricts every list of people).
      def people_batch_ids
        access.people_batch_ids
      end

      def export_format
        params[:format].to_s.downcase.presence
      end

      def check_export_format!(*allowed)
        fmt = export_format
        raise UnprocessableError, "format must be one of #{allowed.join(', ')}" if fmt && allowed.exclude?(fmt)

        fmt
      end

      def send_export(data, type:, filename:)
        send_data data, type: type, filename: filename, disposition: 'attachment'
      end

      def send_xlsx(data, filename)
        send_export(data, type: Exports::XlsxBuilder::XLSX_TYPE, filename: filename)
      end
    end
  end
end
