require 'zip'

module Questions
  # Questions in the upload template format: a ZIP holding questions.xlsx (the template's columns) and images.zip (the question images
  # the sheet names, as <code>.<ext>), ready to be uploaded again under Upload questions > Spreadsheet template.
  # Not in the template, so not exported: option images, reference images and the solution image.
  class TemplateExport < BaseService
    EXTENSIONS = { 'image/png' => '.png', 'image/jpeg' => '.jpg', 'image/webp' => '.webp', 'image/gif' => '.gif' }.freeze

    def initialize(questions:, summary: '')
      super()
      @questions = questions
      @summary = summary
    end

    def call
      images = {}
      rows = @questions.map { |question| row(question, images) }
      DownloadFile.new(io: outer_zip(sheet(rows), images_zip(images)), filename: "questions-#{slug}-#{Date.current.iso8601}.zip",
                       content_type: 'application/zip')
    end

    private

    def row(question, images)
      version = question.current_version
      image_name = collect_image(question, version, images)
      [question.subject.name, question.section.grade.name, question.section.name, question.chapter.name, question.topic.name,
       version.question_text.to_s, image_name.to_s, question.answer_type, *option_cells(version), correct_answer(question, version),
       question.difficulty, question.target_exams.map(&:name).join(', '), question.source.to_s, question.year.to_s,
       question.tags.grep_v(/\A#{Questions::Input::BATCH_PREFIX}/o).join(', '), version.solution_text.to_s]
    end

    def option_cells(version)
      by_label = version.options.index_by(&:label)
      BulkTemplate::OPTIONS.each_index.map { |i| by_label[(65 + i).chr]&.body_text.to_s }
    end

    def correct_answer(question, version)
      case question.answer_type
      when 'numerical' then number(version.numeric_answer || version.numeric_min)
      when 'subjective' then ''
      else Array(version.correct_options).join(',')
      end
    end

    def number(value)
      return '' if value.nil?

      value.to_i == value ? value.to_i.to_s : value.to_s('F')
    end

    def collect_image(question, version, images)
      return nil unless version.question_image.attached?

      blob = version.question_image.blob
      name = "#{question.code}#{EXTENSIONS.fetch(blob.content_type, File.extname(blob.filename.to_s))}"
      images[name] = blob
      name
    end

    def sheet(rows)
      package = Axlsx::Package.new
      package.workbook.add_worksheet(name: 'Questions') do |sheet|
        sheet.add_row BulkTemplate::HEADERS, b: true
        rows.each { |cells| sheet.add_row cells, types: :string } # text only: nothing may be read as a formula
      end
      package.to_stream.read
    end

    def images_zip(images)
      Zip::OutputStream.write_buffer do |zip|
        images.each do |name, blob|
          zip.put_next_entry(name)
          zip.write(blob.download)
        end
      end.string
    end

    def outer_zip(sheet_bytes, images_bytes)
      buffer = Zip::OutputStream.write_buffer do |zip|
        zip.put_next_entry('questions.xlsx')
        zip.write(sheet_bytes)
        zip.put_next_entry('images.zip')
        zip.write(images_bytes)
      end
      StringIO.new(buffer.string)
    end

    def slug = @summary.parameterize.presence || 'questions'
  end
end
