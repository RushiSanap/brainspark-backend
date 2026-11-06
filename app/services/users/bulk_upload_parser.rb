require 'csv'

module Users
  # Reads an uploaded CSV or XLSX file into rows of normalised column => string pairs.
  # Row numbers match the spreadsheet (header = row 1, first student = row 2). Blank rows are skipped.
  class BulkUploadParser < BaseService
    REQUIRED = %w[name location class].freeze
    MAX_ROWS = 2000
    MAX_BYTES = 5.megabytes
    ALIASES = {
      'student_name' => 'name', 'full_name' => 'name', 'user_name' => 'username', 'login' => 'username',
      'roll' => 'roll_number', 'roll_no' => 'roll_number', 'rollno' => 'roll_number', 'roll_number' => 'roll_number',
      'grade' => 'class', 'class_1_12' => 'class', 'std' => 'class', 'standard' => 'class',
      'branch' => 'location', 'centre' => 'location', 'center' => 'location',
      'parent_phone' => 'parent_mobile', 'parent_contact' => 'parent_mobile', 'parent_mobile_no' => 'parent_mobile',
      'student_email' => 'email', 'student_mobile' => 'mobile', 'phone' => 'mobile',
      'extra_time' => 'extra_time_percent', 'extra_time_percentage' => 'extra_time_percent'
    }.freeze
    Row = Struct.new(:number, :cells, keyword_init: true)

    # required / aliases / max_rows / noun let another sheet (the question template) reuse the reading and row numbering.
    def initialize(file:, required: REQUIRED, aliases: ALIASES, max_rows: MAX_ROWS, noun: 'student')
      super()
      @file = file
      @required = required
      @aliases = aliases
      @max_rows = max_rows
      @noun = noun
    end

    def call
      raise UnprocessableError, 'Choose a CSV or XLSX file to upload.' if @file.blank? || !@file.respond_to?(:original_filename)
      raise UnprocessableError, 'The file is larger than 5 MB.' if @file.size > MAX_BYTES

      table = xlsx? ? read_xlsx : read_csv
      build_rows(table)
    end

    private

    def xlsx?
      File.extname(@file.original_filename.to_s).downcase.in?(%w[.xlsx .xlsm])
    end

    def read_csv
      content = @file.read.to_s.dup.force_encoding(Encoding::UTF_8)
      content = content.encode(Encoding::UTF_8, Encoding::Windows_1252) unless content.valid_encoding?
      content = content.delete_prefix('﻿')
      CSV.parse(content, col_sep: content.lines.first.to_s.count(';') > content.lines.first.to_s.count(',') ? ';' : ',')
    rescue CSV::MalformedCSVError => e
      raise UnprocessableError, "The CSV file could not be read: #{e.message}"
    end

    def read_xlsx
      Tempfile.create(['bulk-upload', '.xlsx'], binmode: true) do |tmp|
        tmp.write(@file.read)
        tmp.flush
        sheet = Roo::Excelx.new(tmp.path).sheet(0)
        sheet.last_row.nil? ? [] : (1..sheet.last_row).map { |r| sheet.row(r) }
      end
    rescue Zip::Error, ArgumentError, IOError, NoMethodError, RuntimeError => e
      raise UnprocessableError, "The Excel file could not be read (#{e.class})."
    end

    def build_rows(table) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      raise UnprocessableError, 'The file is empty.' if table.empty?

      headers = table.first.map { |h| normalise_header(h) }
      missing = @required - headers
      raise UnprocessableError, "Missing column(s): #{missing.join(', ')}. Download the template for the expected layout." if missing.any?

      rows = table.each_with_index.drop(1).filter_map do |cells, index|
        values = headers.zip(cells).to_h { |h, v| [h, cell(v)] }.except('')
        Row.new(number: index + 1, cells: values) if values.values.any?(&:present?)
      end
      raise UnprocessableError, "The file has no #{@noun} rows." if rows.empty?
      raise UnprocessableError, "A file can contain at most #{@max_rows} #{@noun.pluralize}." if rows.size > @max_rows

      rows
    end

    def normalise_header(header)
      key = header.to_s.strip.downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_+|_+\z/, '')
      @aliases.fetch(key, key)
    end

    def cell(value)
      case value
      when nil then ''
      when Float then value == value.to_i ? value.to_i.to_s : value.to_s
      when Date, Time then value.to_date.iso8601
      else value.to_s.strip
      end
    end
  end
end
