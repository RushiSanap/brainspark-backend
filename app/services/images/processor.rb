require 'image_processing/vips'

module Images
  # Prepares a question screenshot for fast loading: auto-orient, trim surrounding whitespace,
  # limit width to 1600px and compress. Returns nil when processing is not possible (callers keep the original).
  class Processor < BaseService
    MAX_WIDTH = 1600
    TRIM_MARGIN = 8
    TRIM_THRESHOLD = 12
    FORMATS = { 'image/png' => 'png', 'image/jpeg' => 'jpg', 'image/webp' => 'webp', 'image/gif' => 'png' }.freeze
    CONTENT_TYPES = { 'png' => 'image/png', 'jpg' => 'image/jpeg', 'webp' => 'image/webp' }.freeze

    Result = Struct.new(:file, :filename, :content_type, keyword_init: true)

    def initialize(path:, content_type:, filename: 'image')
      super()
      @path = path.to_s
      @content_type = content_type
      @filename = filename
    end

    def call
      format = FORMATS[@content_type]
      return nil unless format

      processed = build_pipeline(format).call
      Result.new(file: processed, filename: "#{File.basename(@filename, '.*')}.#{format}", content_type: CONTENT_TYPES.fetch(format))
    rescue StandardError, LoadError => e
      Rails.logger.warn("[Images::Processor] #{e.class}: #{e.message}")
      nil
    end

    # Returns [left, top, width, height] of the content box with a small margin, or nil when there is nothing to trim.
    def self.content_box(image)
      return nil if image.width < 16 || image.height < 16 # too small to trim (and vips' median filter needs room)

      flat = image.has_alpha? ? image.flatten(background: [255, 255, 255]) : image
      gray = flat.colourspace(:b_w).extract_band(0)
      background = Array(gray.getpoint(0, 0))
      left, top, width, height = gray.find_trim(threshold: TRIM_THRESHOLD, background: background)
      return nil if width < 1 || height < 1

      left2 = [left - TRIM_MARGIN, 0].max
      top2 = [top - TRIM_MARGIN, 0].max
      right = [left + width + TRIM_MARGIN, image.width].min
      bottom = [top + height + TRIM_MARGIN, image.height].min
      box = [left2, top2, right - left2, bottom - top2]
      box == [0, 0, image.width, image.height] ? nil : box
    end

    private

    def build_pipeline(format)
      pipeline = ImageProcessing::Vips.source(@path).autorot
      pipeline = pipeline.custom { |image| trim(image) }
      pipeline = pipeline.resize_to_limit(MAX_WIDTH, nil)
      saver = format == 'png' ? { strip: true, compression: 9 } : { strip: true, Q: 85 }
      pipeline.convert(format).saver(**saver)
    end

    def trim(image)
      box = self.class.content_box(image)
      box ? image.crop(*box) : image
    end
  end
end
