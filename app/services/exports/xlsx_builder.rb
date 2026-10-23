require 'axlsx'
require 'csv'

module Exports
  # Tiny helpers over caxlsx / csv shared by the export services.
  #   sheets: [{ name:, title: (optional), headers: [...], rows: [[...], ...] }]
  module XlsxBuilder
    XLSX_TYPE = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'.freeze
    FORMULA_PREFIX = /\A[=+\-@\t\r]/

    def self.build(sheets)
      package = Axlsx::Package.new
      workbook = package.workbook
      title_style = workbook.styles.add_style(b: true, sz: 14)
      header_style = workbook.styles.add_style(b: true, bg_color: 'DDEBF7', border: { style: :thin, color: '999999' })
      sheets.each { |sheet| add_sheet(workbook, sheet, title_style, header_style) }
      package.to_stream.read
    end

    def self.add_sheet(workbook, sheet, title_style, header_style)
      workbook.add_worksheet(name: sheet_name(sheet[:name])) do |ws|
        if sheet[:title]
          ws.add_row [safe(sheet[:title])], style: title_style, types: [:string]
          ws.add_row []
        end
        ws.add_row sheet[:headers].map { |h| safe(h) }, style: header_style, types: [:string] * sheet[:headers].size
        sheet[:rows].each { |row| ws.add_row(row.map { |v| cell(v) }, types: row.map { |v| v.is_a?(Numeric) ? nil : :string }) }
      end
    end

    def self.csv(headers, rows)
      CSV.generate do |out|
        out << headers
        rows.each { |row| out << row.map { |v| v.is_a?(Numeric) ? v : safe(v) } }
      end
    end

    # Excel sheet names: max 31 chars, none of : \ / ? * [ ]
    def self.sheet_name(name)
      name.to_s.gsub(%r{[:\\/?*\[\]]}, ' ').strip.first(31).presence || 'Sheet1'
    end

    def self.cell(value)
      value.is_a?(Numeric) ? value : safe(value)
    end

    # Text starting with = + - @ would be run as a formula by spreadsheet apps.
    def self.safe(value)
      text = value.to_s
      text.match?(FORMULA_PREFIX) ? "'#{text}" : text
    end

    def self.filename(*parts, ext)
      base = parts.compact.join('-').downcase.gsub(/[^a-z0-9]+/, '-').gsub(/\A-+|-+\z/, '')
      "#{base.presence || 'export'}.#{ext}"
    end
  end
end
