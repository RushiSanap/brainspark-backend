require 'base64'
require 'tempfile'

# Helpers for the question bank specs: tiny generated images and uploads.
module QuestionHelpers
  ONE_PIXEL_PNG = Base64.decode64('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==')

  def tiny_png_upload(name = 'q.png')
    file = Tempfile.new([File.basename(name, '.*'), '.png'], binmode: true)
    file.write(ONE_PIXEL_PNG)
    file.flush
    (@__uploads ||= []) << file
    Rack::Test::UploadedFile.new(file.path, 'image/png', true, original_filename: name)
  end

  # A white image with a black box inside (so trimming and resizing can be verified). Needs libvips.
  def boxed_png_upload(width: 400, height: 300, box: [100, 80, 120, 60], name: 'boxed.png')
    require 'vips'
    image = Vips::Image.black(width, height).invert
    image = image.draw_rect([0], *box, fill: true)
    file = Tempfile.new(['boxed', '.png'])
    image.write_to_file(file.path)
    (@__uploads ||= []) << file
    Rack::Test::UploadedFile.new(file.path, 'image/png', true, original_filename: name)
  end

  def text_upload(content, name: 'notes.txt', type: 'text/plain')
    file = Tempfile.new([File.basename(name, '.*'), File.extname(name)])
    file.write(content)
    file.flush
    (@__uploads ||= []) << file
    Rack::Test::UploadedFile.new(file.path, type, false, original_filename: name)
  end

  def vips_available?
    require 'vips'
    true
  rescue LoadError
    false
  end
end

RSpec.configure do |config|
  config.include QuestionHelpers
end
