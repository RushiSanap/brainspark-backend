require 'prawn'
require 'prawn/table'

module Users
  # Builds a downloadable hand-out sheet from the entries the caller supplies. Nothing is stored or looked up.
  #   Users::CredentialSheet.call(format: 'xlsx', entries: [{ name:, username:, password:, batch: }])
  #   -> Result(content:, filename:, content_type:)
  class CredentialSheet < BaseService
    Result = Struct.new(:content, :filename, :content_type, keyword_init: true)
    HEADERS = %w[# Name Username Password Batch].freeze
    MAX_ENTRIES = 5000
    TYPES = {
      'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'pdf' => 'application/pdf'
    }.freeze

    def initialize(format:, entries:)
      super()
      @format = format.to_s.downcase
      @entries = normalise(entries)
    end

    def call
      raise UnprocessableError, "Format must be one of: #{TYPES.keys.join(', ')}." unless TYPES.key?(@format)
      raise UnprocessableError, 'Provide at least one entry.' if @entries.empty?
      raise UnprocessableError, "At most #{MAX_ENTRIES} entries are allowed." if @entries.size > MAX_ENTRIES

      content = @format == 'pdf' ? pdf : xlsx
      Result.new(content: content, filename: "credentials-#{Time.zone.today.iso8601}.#{@format}", content_type: TYPES.fetch(@format))
    end

    private

    def normalise(entries)
      Array(entries).filter_map do |entry|
        next unless entry.respond_to?(:to_h)

        entry = entry.to_h.with_indifferent_access
        %i[name username password batch].index_with { |k| entry[k].to_s } if entry[:username].present?
      end
    end

    def rows
      @entries.each_with_index.map { |e, i| [i + 1, e[:name], e[:username], e[:password], e[:batch]] }
    end

    def xlsx
      package = Axlsx::Package.new
      package.workbook.add_worksheet(name: 'Credentials') do |sheet|
        bold = package.workbook.styles.add_style(b: true)
        sheet.add_row HEADERS, style: bold
        rows.each { |row| sheet.add_row row, types: %i[integer string string string string] }
        sheet.column_widths 5, 28, 22, 16, 40
      end
      package.to_stream.read
    end

    def pdf
      doc = Prawn::Document.new(page_size: 'A4', margin: 36)
      doc.text 'BrainSpark - student login details', size: 16, style: :bold
      doc.text "Generated #{Time.zone.now.strftime('%d %b %Y %H:%M')}. Confidential: hand out individually.", size: 9
      doc.move_down 10
      doc.table([HEADERS] + rows, header: true, row_colors: %w[FFFFFF F3F4F6], cell_style: { size: 9, padding: 4 },
                                  column_widths: { 0 => 28, 1 => 130, 2 => 100, 3 => 80, 4 => 185 }) do
        row(0).font_style = :bold
      end
      doc.render
    end
  end
end
