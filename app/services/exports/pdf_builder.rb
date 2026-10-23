require 'prawn'
require 'prawn/table'

module Exports
  # A landscape A4 PDF with a title, a subtitle line and one table (Prawn built-in Helvetica, so text is limited
  # to Latin-1; anything else prints as '?').
  module PdfBuilder
    TYPE = 'application/pdf'.freeze

    def self.table(title:, subtitle:, headers:, rows:)
      Prawn::Document.new(page_size: 'A4', page_layout: :landscape, margin: 24) do |pdf|
        pdf.text safe(title), size: 16, style: :bold
        pdf.text safe(subtitle), size: 9, color: '555555'
        pdf.move_down 8
        data = [headers.map { |h| safe(h) }] + rows.map { |r| r.map { |v| safe(format_value(v)) } }
        pdf.table(data, header: true, width: pdf.bounds.width, cell_style: { size: 8, padding: 3, border_color: 'CCCCCC' }) do |t|
          t.row(0).font_style = :bold
          t.row(0).background_color = 'DDEBF7'
        end
        pdf.number_pages 'Page <page> of <total>', at: [pdf.bounds.right - 100, 0], width: 100, align: :right, size: 8
      end.render
    end

    def self.format_value(value)
      case value
      when Float then value.round(2).to_s.delete_suffix('.0')
      when nil then ''
      else value.to_s
      end
    end

    def self.safe(text)
      text.to_s.encode('Windows-1252', invalid: :replace, undef: :replace, replace: '?').encode('UTF-8')
    end
  end
end
