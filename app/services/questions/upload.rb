module Questions
  # Wraps an uploaded file (ActionDispatch::Http::UploadedFile, Rack::Test::UploadedFile, File...) and
  # checks that it really is an image. The content type is sniffed from the bytes, never trusted from the client.
  class Upload
    ALLOWED_TYPES = %w[image/png image/jpeg image/webp image/gif].freeze
    MAX_BYTES = 15.megabytes

    attr_reader :path, :filename, :content_type

    def self.wrap(file, field: 'image')
      return file if file.is_a?(self)

      new(file, field: field)
    end

    def self.upload?(value)
      return true if value.is_a?(self)

      value.respond_to?(:path) && (value.respond_to?(:original_filename) || value.is_a?(File) || value.is_a?(Tempfile))
    end

    def initialize(file, field: 'image')
      @file = file
      @path = file.respond_to?(:tempfile) ? file.tempfile.path : file.path
      @filename = (file.respond_to?(:original_filename) ? file.original_filename : File.basename(@path)).to_s.presence || 'image'
      @field = field
      validate!
    end

    def open_io
      File.open(path, 'rb')
    end

    private

    def validate!
      raise UnprocessableError, "#{@field} is not a readable file." unless File.file?(path)
      raise UnprocessableError, "#{@field} is empty." if File.empty?(path)
      raise UnprocessableError, "#{@field} is larger than #{MAX_BYTES / 1.megabyte} MB." if File.size(path) > MAX_BYTES

      @content_type = File.open(path, 'rb') { |io| Marcel::MimeType.for(io) }
      return if ALLOWED_TYPES.include?(@content_type)

      raise UnprocessableError, "#{@field} must be a PNG, JPEG, WebP or GIF image."
    end
  end
end
