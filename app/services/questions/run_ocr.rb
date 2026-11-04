module Questions
  # Runs OCR for a question version and stores the result: ocr_text on the version, a suggested question_text
  # (only when none exists yet) and the question's ocr_status (done / failed / unavailable).
  class RunOcr < BaseService
    def initialize(version:)
      super()
      @version = version
      @question = version.question
    end

    def call
      attachment = @version.question_image.attached? ? @version.question_image : @version.original_image
      return finish('unavailable') unless attachment.attached?

      result = attachment.blob.open { |file| Ocr::Extractor.call(image_path: file.path) }
      case result.status
      when :done then store(result.text)
      when :unavailable then finish('unavailable')
      else finish('failed')
      end
    end

    # Suggestions for the review screen: stem and detected options, converted with the LaTeX heuristics.
    def self.suggestion(version)
      suggestion_for(version.ocr_text)
    end

    # The same suggestion for text that is not stored on a version yet (the live read of an image being attached).
    def self.suggestion_for(text)
      return nil if text.blank?

      parsed = Ocr::Parser.call(text)
      { stem: Ocr::LatexHeuristics.call(parsed.stem),
        options: parsed.options.map { |o| { label: o.label, body_text: Ocr::LatexHeuristics.call(o.text) } } }
    end

    private

    def store(text)
      attrs = { ocr_text: text }
      attrs[:question_text] = suggested_text(text) if @version.question_text.blank? && text.present?
      @version.update!(attrs)
      finish('done')
    end

    def suggested_text(text)
      parsed = Ocr::Parser.call(text)
      Ocr::LatexHeuristics.call(parsed.stem).presence
    end

    def finish(status)
      @question.update_columns(ocr_status: status, updated_at: Time.current) if @question.current_version_id == @version.id # rubocop:disable Rails/SkipsModelValidations
      status
    end
  end
end
