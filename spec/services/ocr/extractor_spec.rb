require 'rails_helper'

RSpec.describe Ocr::Extractor do
  let(:image) { tiny_png_upload.path }

  it 'reports :unavailable when the tesseract binary is missing' do
    allow(described_class).to receive(:binary).and_return(nil)
    result = described_class.call(image_path: image)
    expect(result.status).to eq(:unavailable)
  end

  it 'reports :unavailable when the binary cannot be started' do
    allow(described_class).to receive(:binary).and_return('/nonexistent/tesseract')
    expect(described_class.call(image_path: image).status).to eq(:unavailable)
  end

  it 'returns the cleaned text on success' do
    script = Tempfile.new(['fake_tesseract', '.sh'])
    script.write("#!/bin/sh\nprintf 'Line one  \\n\\n\\n\\nLine two\\n'\n")
    script.flush
    File.chmod(0o755, script.path)
    allow(described_class).to receive(:binary).and_return(script.path)
    script.close

    result = described_class.call(image_path: image)
    expect(result).to have_attributes(status: :done, text: "Line one\n\nLine two")
  end

  it 'reports :failed on a non-zero exit' do
    script = Tempfile.new(['fail_tesseract', '.sh'])
    script.write("#!/bin/sh\necho boom >&2\nexit 3\n")
    script.flush
    File.chmod(0o755, script.path)
    allow(described_class).to receive(:binary).and_return(script.path)
    script.close

    result = described_class.call(image_path: image)
    expect(result.status).to eq(:failed)
    expect(result.error).to eq('boom')
  end

  it 'kills the process and reports :failed after the timeout' do
    script = Tempfile.new(['slow_tesseract', '.sh'])
    script.write("#!/bin/sh\nsleep 5\n")
    script.flush
    File.chmod(0o755, script.path)
    allow(described_class).to receive(:binary).and_return(script.path)
    script.close

    result = described_class.call(image_path: image, timeout: 0.3)
    expect(result.status).to eq(:failed)
    expect(result.error).to include('timed out')
  end

  it 'reads text from a real image when tesseract and libvips are installed' do
    skip 'tesseract or libvips is not installed' unless described_class.binary && vips_available?

    text = Vips::Image.text('Which gas is lighter than air', dpi: 300, font: 'sans 20').invert
    file = Tempfile.new(['ocr', '.png'])
    text.write_to_file(file.path)
    result = described_class.call(image_path: file.path)
    expect(result.status).to eq(:done)
    expect(result.text.downcase).to include('gas')
  end
end
