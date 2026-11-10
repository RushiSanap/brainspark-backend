require 'prawn'
require 'prawn/table'
require 'vips'

module Pdf
  # Questions as students see them: the question image or text and the options, numbered, with the question code and difficulty.
  # A question is printed as its image or as its text, never both (together they print the question twice): an image
  # question as the image, a text question as the text, and one set to show both as the image. A question missing the
  # one it is set to shows the other, so nothing prints blank.
  # No solutions. include_answer_key (on by default) prints each question's answer right below it; without it there are no
  # answers. Built with prawn
  # primitives only, so typed text is limited to the built-in fonts' character set (maths is printed as typed); images are unaffected.
  class QuestionBank < BaseService
    BRAND = '1F4E79'.freeze
    MUTED = '666666'.freeze
    MAX_IMAGE_HEIGHT = 260.0
    MAX_OPTION_IMAGE_HEIGHT = 90.0
    PIXEL = 0.75 # points per image pixel
    WHITE_FROM = 232.0 # after the paper colour is corrected, anything from this level up is printed as pure white
    MIN_PAPER = 150 # a channel whose most common bright level is below this has no paper to correct (a dark image)
    MAX_LIFT = 1.7 # the most a channel is brightened to reach white

    def initialize(questions:, summary:, user:, include_answer_key: true)
      super()
      @questions = questions
      @summary = summary
      @user = user
      @include_answer_key = include_answer_key
    end

    def call
      @pdf = Prawn::Document.new(page_size: 'A4', margin: 40, info: { Title: 'BrainSpark questions', Author: 'BrainSpark' })
      paint_pages_white
      header
      @questions.each_with_index { |question, index| render_question(question, index + 1) }
      footer
      name = "questions-#{@summary.parameterize.presence || 'all'}-#{Date.current.iso8601}.pdf"
      Questions::DownloadFile.new(io: StringIO.new(@pdf.render), filename: name, content_type: 'application/pdf')
    end

    private

    attr_reader :pdf

    # Every page gets an explicit white fill under its content, so no viewer, printer or "reader" mode shows an off-white or tinted paper.
    def paint_pages_white
      paint_white
      pdf.on_page_create { paint_white }
    end

    def paint_white
      pdf.canvas do
        pdf.fill_color 'FFFFFF'
        pdf.fill_rectangle [0, pdf.bounds.top], pdf.bounds.right, pdf.bounds.top
        pdf.fill_color '000000'
      end
    end

    def clean(text)
      text.to_s.encode('Windows-1252', invalid: :replace, undef: :replace, replace: '?').encode('UTF-8')
    end

    def header
      pdf.fill_color BRAND
      pdf.text 'BrainSpark', size: 22, style: :bold
      pdf.fill_color '000000'
      pdf.text clean("Questions: #{@summary}"), size: 14, style: :bold
      pdf.fill_color MUTED
      pdf.text clean("#{@questions.size} questions  |  #{Time.current.strftime('%d %b %Y')}  |  downloaded by #{@user.name}"), size: 10
      pdf.fill_color '000000'
      pdf.stroke_horizontal_rule
      pdf.move_down 12
    end

    def render_question(question, number)
      version = question.current_version
      text, image = question_body(version)
      options = option_entries(version)
      keep_together(text, image, options, answer?(question))
      pdf.fill_color MUTED
      pdf.text clean("#{number}.   #{question.code}  |  #{question.difficulty.capitalize}"), size: 9, style: :bold
      pdf.fill_color '000000'
      pdf.text text, size: 11 if text.present?
      draw_image(image) if image
      options.each { |option| draw_option(option) }
      draw_answer(question) if answer?(question)
      divider
    end

    # The text and the image to print for a question: one of them, by how the question is shown to students.
    def question_body(version)
      text = clean(version.question_text)
      image = load_image(version.question_image, MAX_IMAGE_HEIGHT) if version.question_image.attached?
      return [text, nil] if version.display_mode == 'text' && text.present?
      return ['', image] if image

      [text, nil]
    end

    def divider
      pdf.move_down 10
      pdf.stroke_color 'DDDDDD'
      pdf.stroke_horizontal_rule
      pdf.stroke_color '000000'
      pdf.move_down 10
    end

    # Starts a new page when the question would not fit in what is left of this one (unless it is at the top already).
    def keep_together(text, image, options, answer)
      needed = 24 + image_height(image) + (answer ? 20 : 0) + options.sum { |option| 16 + image_height(option[:image]) }
      needed += pdf.height_of(text, size: 11, width: pdf.bounds.width) if text.present?
      at_top = pdf.cursor >= pdf.bounds.height - 60
      pdf.start_new_page if !at_top && needed > pdf.cursor && needed < pdf.bounds.height
    end

    def image_height(image)
      image ? image[:height] + 8 : 0
    end

    def option_entries(version)
      return [] unless version.option_mode == 'separate'

      version.options.map do |option|
        image = load_image(option.image, MAX_OPTION_IMAGE_HEIGHT) if option.image.attached?
        { line: clean("(#{option.label}) #{option.body_text}").strip, image: image }
      end
    end

    # An image attachment as a JPEG (white behind any transparency) with the size it is drawn at, no taller than
    # max_height; or a marker that it could not be read, so one bad image does not stop the whole file.
    def load_image(attachment, max_height)
      img = Vips::Image.new_from_buffer(attachment.download, '')
      img = img.flatten(background: [255, 255, 255]) if img.has_alpha?
      img = whiten(img)
      scale = [pdf.bounds.width / img.width, max_height / img.height, PIXEL].min
      { data: img.write_to_buffer('.jpg', Q: 85), width: img.width * scale, height: img.height * scale }
    rescue StandardError => e
      Rails.logger.warn("[Pdf::QuestionBank] image skipped: #{e.class}: #{e.message}")
      { error: true, height: 14 }
    end

    # Makes the paper of a scan or photo pure white. The paper level of each colour channel is found (its most common bright level),
    # and each channel is lifted so that level becomes white, so a cream, grey or yellowish page loses its tint, not just some of its
    # brightness. Then anything close to white is snapped to white. Dark marks (text, diagrams) stay dark, and an image whose paper is
    # already white is unchanged.
    def whiten(img)
      img = img.colourspace(:srgb) if %i[rgb16 grey16].include?(img.interpretation)
      lifts = paper_levels(img).map { |level| level ? [255.0 / level, MAX_LIFT].min : 1.0 }
      zeros = Array.new(img.bands, 0)
      balanced = img.linear(lifts, zeros).cast(:uchar)
      balanced.linear(Array.new(img.bands, 255.0 / WHITE_FROM), zeros).cast(:uchar)
    end

    # The paper level of every band: the most common level from MIN_PAPER up, or nil when there is no such paper.
    def paper_levels(img)
      Array.new(img.bands) do |band|
        counts = img.extract_band(band).hist_find.to_a.flatten
        level = (MIN_PAPER..255).max_by { |value| counts[value] }
        counts[level].positive? ? level : nil
      end
    end

    def draw_image(image)
      if image[:error]
        pdf.fill_color MUTED
        pdf.text '[an image could not be added]', size: 9
        pdf.fill_color '000000'
      else
        pdf.move_down 4
        pdf.image StringIO.new(image[:data]), width: image[:width], height: image[:height]
      end
    end

    def draw_option(option)
      pdf.indent(14) do
        pdf.text option[:line], size: 11
        draw_image(option[:image]) if option[:image]
      end
    end

    # A subjective question has no answer to print; the others show theirs under the question.
    def answer?(question)
      @include_answer_key && question.answer_type != 'subjective'
    end

    def draw_answer(question)
      pdf.move_down 4
      pdf.fill_color BRAND
      pdf.text clean("Answer: #{answer_text(question)}"), size: 11, style: :bold
      pdf.fill_color '000000'
    end

    def answer_text(question)
      version = question.current_version
      case question.answer_type
      when 'numerical' then (version.numeric_answer || version.numeric_min).to_s('F').delete_suffix('.0')
      when 'subjective' then '-'
      else Array(version.correct_options).join(', ')
      end
    end

    def footer
      pdf.number_pages 'Page <page> of <total>', at: [pdf.bounds.right - 100, -10], width: 100, align: :right, size: 8
      pdf.repeat(:all) do
        pdf.fill_color MUTED
        pdf.draw_text "Generated #{Time.current.strftime('%d %b %Y %H:%M')} - BrainSpark", at: [0, -10], size: 8
        pdf.fill_color '000000'
      end
    end
  end
end
