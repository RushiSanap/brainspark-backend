require 'zip'
require 'tmpdir'

module Questions
  # Checks or imports a spreadsheet of questions (CSV/XLSX, see Questions::BulkTemplate) together with a ZIP of the images it names.
  # All-or-nothing, like Users::BulkUpload: if any row has a problem nothing is saved and every problem is reported.
  # With dry_run it only checks. Imported rows are saved with the internal `imported` status: they are held back from every list
  # until their owner decides Draft or Ready on the review page. The sheet and the ZIP are kept on a QuestionUpload.
  #
  #   result = Questions::TemplateImport.call(user:, file:, images_zip:, dry_run: false)
  #   result.ok?, result.row_errors [{ row:, name:, messages: [] }], result.questions, result.warnings, result.upload
  class TemplateImport < BaseService
    MAX_ROWS = 100
    MAX_ZIP_ENTRIES = 500
    MAX_ZIP_BYTES = 150.megabytes
    REQUIRED_COLUMNS = %w[subject class section chapter topic answer_type].freeze
    ALIASES = {
      'grade' => 'class', 'std' => 'class', 'standard' => 'class', 'question' => 'question_text', 'text' => 'question_text',
      'image' => 'image_file', 'image_name' => 'image_file', 'file' => 'image_file', 'type' => 'answer_type',
      'answer' => 'correct_answer', 'correct' => 'correct_answer', 'correct_option' => 'correct_answer',
      'correct_options' => 'correct_answer',
      'exams' => 'target_exams', 'target_exam' => 'target_exams', 'solution' => 'solution_text', 'level' => 'difficulty'
    }.freeze
    Result = Struct.new(:questions, :row_errors, :warnings, :total_rows, :dry_run, :upload, keyword_init: true) do
      def ok? = row_errors.empty?
    end

    def initialize(user:, file:, images_zip:, dry_run: true)
      super()
      @user = user
      @file = file
      @zip_file = images_zip
      @dry_run = dry_run
      @row_errors = []
      @entries = []
      @used = Set.new
    end

    def call
      rows = Users::BulkUploadParser.call(file: @file, required: REQUIRED_COLUMNS, aliases: ALIASES, max_rows: MAX_ROWS, noun: 'question')
      Dir.mktmpdir('question-import') do |dir|
        open_zip { |zip| run(rows, index_zip(zip), dir) }
      end
      finish(rows)
    end

    private

    def run(rows, images, dir)
      @images = images
      @dir = dir
      @token = SecureRandom.alphanumeric(10).downcase
      ActiveRecord::Base.transaction do
        rows.each { |row| process(row) }
        @upload = store_upload(rows.size) if @row_errors.empty? && !@dry_run
        raise ActiveRecord::Rollback if @row_errors.any? || @dry_run
      end
    end

    def finish(rows)
      ok = @row_errors.empty?
      enqueue_ocr if ok && !@dry_run
      questions = ok ? @entries.map { |e| e.except(:question) } : []
      Result.new(questions: questions, row_errors: @row_errors, warnings: warnings, total_rows: rows.size, dry_run: @dry_run,
                 upload: ok ? @upload : nil)
    end

    # ---- the ZIP ---------------------------------------------------------------------------------------------------

    def open_zip(&)
      unless Questions::Upload.upload?(@zip_file) && File.extname(@zip_file.try(:original_filename).to_s).casecmp?('.zip')
        raise UnprocessableError, 'Upload the ZIP of images named in the sheet (a .zip file), even if no row uses an image.'
      end

      Zip::File.open(zip_path, &)
    rescue Zip::Error
      raise UnprocessableError, 'The ZIP file could not be read. Check that it is a valid .zip file.'
    end

    def zip_path = @zip_file.respond_to?(:tempfile) ? @zip_file.tempfile.path : @zip_file.path

    # { 'q1.png' => [entry, ...] } by lower-case base name; folders and macOS/hidden files are skipped.
    def index_zip(zip)
      entries = zip.entries.reject { |e| skipped?(e) }
      raise UnprocessableError, "The ZIP can hold at most #{MAX_ZIP_ENTRIES} files." if entries.size > MAX_ZIP_ENTRIES

      too_big = entries.sum(&:size) > MAX_ZIP_BYTES
      raise UnprocessableError, "The ZIP is larger than #{MAX_ZIP_BYTES / 1.megabyte} MB when unpacked." if too_big

      entries.group_by { |e| File.basename(e.name).downcase }
    end

    def skipped?(entry)
      entry.directory? || entry.name.start_with?('__MACOSX/') || File.basename(entry.name).start_with?('.')
    end

    def extract(entry)
      path = File.join(@dir, "#{@used.size}-#{File.basename(entry.name).gsub(/[^\w.-]/, '_')}")
      File.binwrite(path, entry.get_input_stream.read)
      File.open(path, 'rb')
    end

    def warnings
      unused = @images.keys - @used.to_a
      return [] if @images.blank? || unused.empty?

      shown = unused.first(10).join(', ') + (unused.size > 10 ? ' …' : '')
      ["#{unused.size} #{'image'.pluralize(unused.size)} in the ZIP #{unused.size == 1 ? 'is' : 'are'} not used by any row: #{shown}."]
    end

    # ---- rows ------------------------------------------------------------------------------------------------------

    def process(row)
      v = row.cells
      problems = []
      found = TemplateTaxonomy.find(v)
      problems.concat(found.problems)
      answer_type = answer_type_of(v, problems)
      file = image_for(v['image_file'], problems)
      problems << 'Give the question text or an image_file.' if v['question_text'].blank? && v['image_file'].blank?
      attrs = build_attrs(v, found.topic, answer_type, file, problems)
      return add_errors(row, problems) if problems.any?

      create(row, attrs, found.path, file)
    ensure
      file&.close
    end

    def build_attrs(values, topic, answer_type, file, problems)
      attrs = common_attrs(values, topic, answer_type, problems)
      attrs.merge!(answer_attrs(values, answer_type, file, problems)) if answer_type
      attrs[:question_image] = Questions::Upload.wrap(file, field: values['image_file'].to_s) if file
      attrs[:display_mode] = display_mode(attrs[:question_text], file)
      attrs
    rescue UnprocessableError => e
      problems.concat(e.errors)
      attrs || {}
    end

    def common_attrs(values, topic, answer_type, problems)
      difficulty = values['difficulty'].to_s.downcase.presence || 'medium'
      problems << "difficulty must be easy, medium or hard (got '#{values['difficulty']}')." unless Question.difficulties.key?(difficulty)
      nature = answer_type == 'subjective' ? 'subjective' : 'objective'
      { topic_id: topic&.id, answer_type: answer_type, nature: nature, difficulty: difficulty,
        source: values['source'].presence, year: year_of(values['year'], problems), tags: list(values['tags']),
        target_exam_ids: exam_ids(values['target_exams'], problems), question_text: values['question_text'].presence,
        solution_text: values['solution_text'].presence }
    end

    def display_mode(text, file)
      return 'both' if text.present? && file
      return 'image' if file

      'text'
    end

    def create(row, attrs, path, file)
      question = nil
      ActiveRecord::Base.transaction(requires_new: true) do
        question = Questions::Create.call(user: @user, attrs: attrs, extra_tags: ["#{Questions::Input::BATCH_PREFIX}#{@token}"],
                                          enqueue_ocr: false, hold: true)
      end
      @entries << { row: row.number, question_id: question.id, code: question.code, topic_path: path, answer_type: attrs[:answer_type],
                    image: file && File.basename(attrs[:question_image].filename.to_s), question_text: attrs[:question_text]&.truncate(80),
                    question: question }
    rescue UnprocessableError => e
      add_errors(row, e.errors)
    rescue CanCan::AccessDenied
      add_errors(row, ["You are not assigned to the subject '#{row.cells['subject']}'."])
    rescue ActiveRecord::RecordInvalid => e
      add_errors(row, e.record.errors.full_messages)
    end

    def add_errors(row, messages)
      name = row.cells['question_text'].to_s.truncate(60).presence || row.cells['image_file'].presence
      @row_errors << { row: row.number, name: name, messages: messages }
    end

    # ---- cells -----------------------------------------------------------------------------------------------------

    def norm(text) = text.to_s.squish.downcase

    def list(text) = text.to_s.split(',').map(&:squish).compact_blank.uniq

    def answer_type_of(values, problems)
      type = norm(values['answer_type'])
      return type if Question.answer_types.key?(type)

      problems << "answer_type must be single, multiple, numerical or subjective (got '#{values['answer_type']}')."
      nil
    end

    def year_of(text, problems)
      return nil if text.blank?
      return text.to_i if text.match?(/\A\d{4}\z/)

      problems << "year must be 4 digits (got '#{text}')."
      nil
    end

    def exam_ids(text, problems)
      list(text).filter_map do |name|
        exam = TargetExam.find_by(['lower(name) = ? AND active = TRUE', norm(name)])
        note(problems, "Target exam '#{name}' was not found.") unless exam
        exam&.id
      end
    end

    def note(problems, messages, result = nil)
      problems.concat(Array(messages))
      result
    end

    # ---- images and the answer key ---------------------------------------------------------------------------------

    def image_for(name, problems)
      return nil if name.blank?

      found = @images[File.basename(name.to_s.tr('\\', '/')).downcase]
      return note(problems, "image_file '#{name}' is not in the ZIP.") unless found
      if found.size > 1
        return note(problems,
                    "image_file '#{name}' appears #{found.size} times in the ZIP (#{found.map(&:name).join(', ')}).")
      end

      entry = found.first
      too_big = entry.size > Questions::Upload::MAX_BYTES
      return note(problems, "image '#{name}' is larger than #{Questions::Upload::MAX_BYTES / 1.megabyte} MB.") if too_big

      @used << File.basename(entry.name).downcase
      extract(entry)
    end

    def answer_attrs(values, answer_type, file, problems)
      case answer_type
      when 'subjective' then {}
      when 'numerical' then numerical(values, problems)
      else choice(values, file, problems)
      end
    end

    def numerical(values, problems)
      text = values['correct_answer'].to_s.tr(',', '.').strip
      return note(problems, 'correct_answer is required: the number the answer must equal.', {}) if text.blank?
      unless text.match?(/\A-?\d+(\.\d+)?\z/)
        return note(problems, "correct_answer must be a number (got '#{values['correct_answer']}').",
                    {})
      end

      { numeric_answer: text }
    end

    def choice(values, file, problems)
      options = BulkTemplate::OPTIONS.each_with_index.filter_map { |col, i| [(65 + i).chr, values[col]] if values[col].present? }
      labels = options.map(&:first)
      problems << 'Fill the options in order from option_a (no gaps).' if labels != ('A'..).first(labels.size)
      attrs = option_attrs(options, file, problems)
      attrs[:correct_options] = correct_options(values, attrs[:option_count], problems)
      attrs
    end

    def option_attrs(options, file, problems)
      if options.empty?
        problems << 'Give the options (option_a, option_b, ...) or an image_file that contains them.' unless file
        return { option_mode: 'in_image', option_count: 4 }
      end
      problems << 'Give at least two options.' if options.size < 2
      { option_mode: 'separate', option_count: options.size, options: options.each_with_index.map do |(l, t), i|
        { label: l, body_text: t, position: i }
      end }
    end

    def correct_options(values, count, problems)
      letters = values['correct_answer'].to_s.upcase.scan(/[A-F]/).uniq
      problems << 'correct_answer is required (for example B, or A,C for multiple).' if letters.empty?
      allowed = ('A'..).first(count || 4)
      bad = letters - allowed
      problems << "correct_answer #{bad.join(', ')} is not one of the options (#{allowed.join(', ')})." if bad.any?
      letters
    end

    # ---- the kept upload -------------------------------------------------------------------------------------------

    def store_upload(total)
      upload = QuestionUpload.create!(user: @user, token: @token, kind: 'template', total_rows: total, created_count: @entries.size,
                                      result: @entries.map { |e| e.slice(:row, :question_id, :code, :topic_path, :image) })
      upload.sheet.attach(io: File.open(path_of(@file), 'rb'), filename: filename_of(@file), content_type: content_type_of(@file))
      upload.images_zip.attach(io: File.open(zip_path, 'rb'), filename: filename_of(@zip_file), content_type: 'application/zip')
      upload
    end

    def path_of(file) = file.respond_to?(:tempfile) ? file.tempfile.path : file.path
    def filename_of(file) = (file.respond_to?(:original_filename) ? file.original_filename : File.basename(file.path)).to_s
    def content_type_of(file) = file.try(:content_type).presence || 'application/octet-stream'

    def enqueue_ocr
      @entries.each do |entry|
        question = entry[:question]
        QuestionOcrJob.perform_later(question.id, question.current_version_id) if question.ocr_status == 'pending'
      end
    end
  end
end
