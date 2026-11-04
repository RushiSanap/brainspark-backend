module Questions
  # Reads the text of an image that is being attached to a question and is not saved yet, so the form can fill the text and
  # options straight away instead of after saving. Nothing is stored. Returns { status:, ocr_text:, suggestion: } with status
  # done, failed or unavailable (Tesseract not installed), like the stored question's ocr_status.
  class OcrPreview < BaseService
    MAX_BYTES = 15.megabytes

    def initialize(file:)
      super()
      @file = file
    end

    def call
      check_file!
      result = Ocr::Extractor.call(image_path: @file.path)
      { status: result.status.to_s, ocr_text: result.text, suggestion: result.done? ? RunOcr.suggestion_for(result.text) : nil }
    end

    private

    def check_file!
      raise UnprocessableError, 'Choose an image file.' unless @file.respond_to?(:path) && @file.respond_to?(:content_type)
      raise UnprocessableError, 'The file must be an image.' unless @file.content_type.to_s.start_with?('image/')
      raise UnprocessableError, 'The image is larger than 15 MB.' if @file.size > MAX_BYTES
    end
  end
end
