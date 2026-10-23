require 'csv'

module Questions
  # Applies an answer-key sheet (CSV or XLSX with columns `sequence` and `answer`) to the drafts of an upload batch.
  # `sequence` is the 1-based position of the screenshot in the bulk upload. Answers: "A", "A,C", "AC", "(B)", digits 1-6
  # (read as A-F) for MCQs, and a number for numerical questions. Keys are written into the draft's current version
  # (draft set-up, no new version). Rows that cannot be applied are reported; the others still apply.
  class AnswerKeyImport < BaseService
    Result = Struct.new(:upload_batch, :applied, :total_rows, :errors, keyword_init: true)
    LABELS = %w[A B C D E F].freeze

    def initialize(user:, file:, upload_batch: nil)
      super()
      @user = user
      @upload = file
      @batch = upload_batch.presence
    end

    def call
      raise UnprocessableError, 'Attach the answer key file (CSV or XLSX).' unless Questions::Upload.upload?(@upload)

      rows = read_rows
      @batch ||= latest_batch
      raise UnprocessableError, 'No upload batch found. Pass upload_batch.' unless @batch

      questions = batch_questions
      raise UnprocessableError, 'That upload batch has no questions you can see.' if questions.empty?

      apply(rows, questions)
    end

    private

    def latest_batch
      tag = Question.where(created_by_id: @user.id).where("array_to_string(tags, ',') LIKE 'batch:%'").order(id: :desc).pick(:tags)
      tag&.find { |t| t.start_with?(Questions::Input::BATCH_PREFIX) }&.delete_prefix(Questions::Input::BATCH_PREFIX)
    end

    def batch_questions
      Question.where('? = ANY (questions.tags)', "#{Questions::Input::BATCH_PREFIX}#{@batch}").order(:id).includes(:current_version).to_a
    end

    def apply(rows, questions)
      errors = []
      applied = 0
      seen = {}
      rows.each do |row|
        problem = apply_row(row, questions, seen)
        problem ? errors << { row: row[:line], sequence: row[:sequence], error: problem } : applied += 1
      end
      Result.new(upload_batch: @batch, applied: applied, total_rows: rows.size, errors: errors)
    end

    def apply_row(row, questions, seen) # rubocop:disable Metrics/CyclomaticComplexity
      sequence = row[:sequence]
      return 'Sequence must be a whole number starting at 1.' unless sequence&.positive?
      return "Sequence #{sequence} appears more than once." if seen[sequence]

      seen[sequence] = true
      question = questions[sequence - 1]
      return "The batch has only #{questions.size} questions." unless question
      return "Question #{question.id} is not a draft." unless question.draft?
      return 'You may not edit questions of this subject.' unless Questions::Access.can_write?(@user, question.subject_id)

      write_key(question, row[:answer])
    rescue UnprocessableError => e
      e.errors.join(' ')
    end

    def write_key(question, answer)
      version = question.current_version
      case question.answer_type
      when 'single', 'multiple'
        version.update!(correct_options: parse_options(answer, question, version))
      when 'numerical'
        version.update!(numeric_answer: parse_number(answer), numeric_min: nil, numeric_max: nil)
      else
        return 'Subjective questions have no answer key.'
      end
      nil
    end

    def parse_options(answer, question, version) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      tokens = answer.to_s.upcase.gsub(/[()\[\]]/, '').split(%r{[\s,;/&+]+}).compact_blank
      tokens = tokens.first.chars if tokens.size == 1 && tokens.first.match?(/\A[A-F]{2,}\z/)
      labels = tokens.map { |t| t.match?(/\A[1-6]\z/) ? LABELS[t.to_i - 1] : t }.uniq.sort
      raise UnprocessableError, "Could not read the answer \"#{answer}\"." if labels.empty?

      allowed = LABELS.first(version.option_count)
      bad = labels - allowed
      raise UnprocessableError, "Option #{bad.join(', ')} is not one of #{allowed.join('/')}." if bad.any?
      raise UnprocessableError, 'A single-correct question needs exactly one option.' if question.answer_type_single? && labels.size != 1

      labels
    end

    def parse_number(answer)
      value = BigDecimal(answer.to_s.strip)
      raise ArgumentError unless value.finite? && value.abs < 10**13

      value
    rescue ArgumentError, TypeError
      raise UnprocessableError, "\"#{answer}\" is not a number."
    end

    # ---- reading the sheet ----
    def read_rows # rubocop:disable Metrics/CyclomaticComplexity
      raw = File.extname(@upload.try(:original_filename).to_s).downcase == '.csv' ? csv_rows : sheet_rows
      header = raw.first.to_a.map { |h| h.to_s.strip.downcase }
      seq_col = header.index('sequence')
      ans_col = header.index('answer')
      raise UnprocessableError, 'The file needs the columns "sequence" and "answer" in the first row.' unless seq_col && ans_col

      raw.drop(1).each_with_index.filter_map do |cells, i|
        next if cells.to_a.all? { |c| c.to_s.strip.empty? }

        { line: i + 2, sequence: integer(cells[seq_col]), answer: normalize_cell(cells[ans_col]) }
      end
    end

    def csv_rows
      content = File.read(@upload.try(:tempfile)&.path || @upload.path, encoding: 'bom|utf-8')
      CSV.parse(content)
    rescue CSV::MalformedCSVError => e
      raise UnprocessableError, "The CSV file could not be read: #{e.message}"
    end

    def sheet_rows
      path = @upload.try(:tempfile)&.path || @upload.path
      sheet = Roo::Spreadsheet.open(path, extension: :xlsx)
      (sheet.first_row..sheet.last_row).map { |r| sheet.row(r) }
    rescue StandardError => e
      raise UnprocessableError, "The spreadsheet could not be read (use .xlsx or .csv): #{e.class}" unless e.is_a?(UnprocessableError)

      raise
    end

    def integer(value)
      return value.to_i if value.is_a?(Numeric) && value == value.to_i

      Integer(value.to_s.strip, 10)
    rescue ArgumentError, TypeError
      nil
    end

    def normalize_cell(value)
      value.is_a?(Float) && value == value.to_i ? value.to_i.to_s : value.to_s.strip
    end
  end
end
