module Audit
  # Excel export of audit rows (call with the relation from Audit::Search). Capped so one export cannot exhaust memory.
  class ExportXlsx < BaseService
    MAX_ROWS = 50_000
    HEADERS = ['Time', 'Actor', 'Username', 'Role', 'Action', 'Record type', 'Record id', 'Changes', 'Details', 'IP address',
               'User agent'].freeze

    def initialize(logs:)
      super()
      @logs = logs
    end

    def call
      package = Axlsx::Package.new
      package.workbook.add_worksheet(name: 'Audit log') do |sheet|
        sheet.add_row HEADERS, style: package.workbook.styles.add_style(b: true)
        @logs.limit(MAX_ROWS).each { |log| sheet.add_row row(log) }
        sheet.column_widths 22, 22, 18, 10, 26, 16, 10, 50, 40, 16, 30
      end
      package.to_stream.read
    end

    private

    def row(log)
      actor = log.actor
      [log.created_at.in_time_zone.strftime('%Y-%m-%d %H:%M:%S'), actor&.name, actor&.username, actor&.role, log.action,
       log.auditable_type, log.auditable_id, log.changeset.presence&.to_json, log.metadata.presence&.to_json,
       log.ip_address, log.user_agent]
    end
  end
end
