require 'rails_helper'

RSpec.describe Images::Processor do
  before { skip 'libvips is not available' unless vips_available? }

  def dimensions(file)
    image = Vips::Image.new_from_file(file.path)
    [image.width, image.height]
  end

  it 'trims surrounding whitespace, keeping a small margin' do
    upload = boxed_png_upload(width: 400, height: 300, box: [100, 80, 120, 60])
    result = described_class.call(path: upload.path, content_type: 'image/png', filename: 'boxed.png')
    width, height = dimensions(result.file)
    expect(width).to be_between(120, 120 + (2 * described_class::TRIM_MARGIN) + 2)
    expect(height).to be_between(60, 60 + (2 * described_class::TRIM_MARGIN) + 2)
    expect(result).to have_attributes(content_type: 'image/png', filename: 'boxed.png')
  end

  it 'limits the width to 1600px keeping the aspect ratio' do
    upload = boxed_png_upload(width: 2400, height: 1200, box: [0, 0, 2400, 1200])
    result = described_class.call(path: upload.path, content_type: 'image/png')
    expect(dimensions(result.file)).to eq([1600, 800])
  end

  it 'does not enlarge small images or fail on a blank image' do
    result = described_class.call(path: tiny_png_upload.path, content_type: 'image/png')
    expect(dimensions(result.file)).to eq([1, 1])
  end

  it 'returns nil (caller keeps the original) for unsupported or broken input' do
    expect(described_class.call(path: tiny_png_upload.path, content_type: 'application/pdf')).to be_nil
    broken = text_upload('not an image', name: 'x.png')
    expect(described_class.call(path: broken.path, content_type: 'image/png')).to be_nil
  end
end
