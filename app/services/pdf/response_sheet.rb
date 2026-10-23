module Pdf
  # Every question with the student's answer, the correct answer (when the exam shows answers), marks and the solution
  # (when the exam shows solutions). Question and solution images are embedded when they are PNG or JPEG.
  class ResponseSheet < Base
    IMAGE_TYPES = %w[image/png image/jpeg].freeze
    MAX_IMAGE_HEIGHT = 220

    private

    def title = 'Response sheet'

    def build
      section_title('Result')
      score_summary
      section_title('Questions')
      responses.each { |response| question_block(response) }
    end

    def responses
      @attempt.responses.includes(exam_question: [:question, { question_version: %i[question] }]).to_a
              .sort_by { |r| @attempt.question_order.index(r.exam_question_id) || 0 }
    end

    def question_block(response) # rubocop:disable Metrics/AbcSize
      eq = response.exam_question
      number = @attempt.question_order.index(eq.id).to_i + 1
      pdf.start_new_page if pdf.cursor < 140
      pdf.fill_color BRAND
      pdf.text "Q#{number}  (#{eq.question.answer_type.humanize}, #{format('%g', eq.marks)} marks)", size: 10, style: :bold
      pdf.fill_color '000000'
      embed(eq.question_version.question_image)
      details(response, eq)
      pdf.move_down 6
      pdf.stroke_color 'DDDDDD'
      pdf.stroke_horizontal_rule
      pdf.stroke_color '000000'
      pdf.move_down 6
    end

    def details(response, exam_question)
      lines = ["Your answer: #{answer_text(response)}"]
      lines << "Correct answer: #{correct_text(exam_question)}" if @visibility.answers?
      marks = format('%g', response.marks_awarded.to_f)
      lines << "Result: #{response.outcome.to_s.humanize}, marks #{marks}, time #{response.time_spent_seconds}s"
      lines.each { |line| pdf.text clean(line), size: 9 }
      return unless @visibility.solutions?

      version = exam_question.question_version
      pdf.text clean("Solution: #{version.solution_text}"), size: 9 if version.solution_text.present?
      embed(version.solution_image)
    end

    def answer_text(response)
      return response.numeric_value.to_f.to_s unless response.numeric_value.nil?

      response.selected_options.presence&.join(', ') || 'Not answered'
    end

    def correct_text(exam_question)
      key = exam_question.effective_key
      return key[:correct_options].join(', ') if key[:correct_options].present?
      return "#{key[:numeric_min].to_f} to #{key[:numeric_max].to_f}" if key[:numeric_min] && key[:numeric_max]

      key[:numeric_answer].to_f.to_s
    end

    def embed(attachment)
      return unless attachment&.attached? && IMAGE_TYPES.include?(attachment.content_type)

      pdf.image StringIO.new(attachment.download), fit: [pdf.bounds.width, MAX_IMAGE_HEIGHT]
      pdf.move_down 4
    rescue StandardError => e
      Rails.logger.warn("PDF image skipped: #{e.class}: #{e.message}")
    end
  end
end
