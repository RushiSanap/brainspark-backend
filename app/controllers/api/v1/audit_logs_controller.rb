module Api
  module V1
    class AuditLogsController < ApplicationController
      FILTERS = %i[actor_id action auditable_type auditable_id from to q].freeze

      before_action :require_admin!

      # GET /api/v1/audit_logs?actor_id=&action=&auditable_type=&auditable_id=&from=&to=&q=&page=&per_page=
      def index
        render_page(Audit::Search.call(params: filters), AuditLogSerializer)
      end

      # GET /api/v1/audit_logs/export?(same filters)  -> .xlsx download
      def export
        logs = Audit::Search.call(params: filters)
        audit!('audit_logs.export', nil, metadata: { filters: filters.compact_blank })
        send_data Audit::ExportXlsx.call(logs: logs), filename: "audit-log-#{Time.zone.today.iso8601}.xlsx", disposition: 'attachment',
                                                      type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
      end

      private

      # `action` is also a reserved Rails routing param, so filters are read from the query string directly.
      def filters
        request.query_parameters.slice(*FILTERS.map(&:to_s)).with_indifferent_access
      end
    end
  end
end
