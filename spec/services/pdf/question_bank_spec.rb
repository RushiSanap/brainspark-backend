require 'rails_helper'

RSpec.describe Pdf::QuestionBank do
  let(:admin) { create(:user, :admin) }
  let(:topic) { create(:topic) }

  def make_question(**attrs)
    base = { topic_id: topic.id, difficulty: 'easy', answer_type: 'single', option_mode: 'in_image', option_count: 4,
             correct_options: ['A'] }
    Questions::Create.call(user: admin, attrs: base.merge(attrs), enqueue_ocr: false)
  end

  # The text drawn on the pages (prawn writes it as hex strings), and how many images are on them.
  def printed(question, **)
    file = described_class.call(questions: [question], summary: 'all', user: admin, **)
    raw = file.io.string.b
    { text: raw.scan(/<([0-9a-f]+)>/).flatten.map { |hex| [hex].pack('H*') }.join, images: raw.scan(%r{/Subtype /Image}).size }
  end

  it 'prints an image question as its image only, not its text as well' do
    question = make_question(question_image: tiny_png_upload, question_text: 'TYPEDWORDS', display_mode: 'image')
    expect(printed(question)).to include(images: 1)
    expect(printed(question)[:text]).not_to include('TYPEDWORDS')
  end

  it 'prints a text question as its text only, not its image as well' do
    question = make_question(question_image: tiny_png_upload, question_text: 'TYPEDWORDS', display_mode: 'text')
    expect(printed(question)).to include(images: 0)
    expect(printed(question)[:text]).to include('TYPEDWORDS')
  end

  it 'prints a question set to show both as its image only' do
    question = make_question(question_image: tiny_png_upload, question_text: 'TYPEDWORDS', display_mode: 'both')
    expect(printed(question)).to include(images: 1)
    expect(printed(question)[:text]).not_to include('TYPEDWORDS')
  end

  it 'falls back to what the question has, so nothing prints blank' do
    image_set_but_only_text = make_question(question_text: 'TYPEDWORDS', display_mode: 'image')
    expect(printed(image_set_but_only_text)[:text]).to include('TYPEDWORDS')
    text_set_but_only_image = make_question(question_image: tiny_png_upload, display_mode: 'text')
    expect(printed(text_set_but_only_image)).to include(images: 1)
  end

  it 'prints the option images of a question whose options are separate' do
    options = [{ label: 'A', body_text: 'ALPHAOPT', position: 0 }, { label: 'B', body_text: 'BETAOPT', position: 1 }]
    question = make_question(question_text: 'TYPEDWORDS', display_mode: 'text', option_mode: 'separate', options: options)
    upload = tiny_png_upload
    question.current_version.options.find_by(label: 'B').image.attach(io: upload.open, filename: 'b.png', content_type: 'image/png')
    result = printed(question.reload)
    expect(result[:images]).to eq(1)
    expect(result[:text]).to include('ALPHAOPT', 'BETAOPT')
  end

  describe 'the answers' do
    let(:question) { make_question(question_text: 'TYPEDWORDS', display_mode: 'text', correct_options: ['C']) }

    it 'prints each answer right under its question, in the order of the questions, with no key page at the end' do
      second = make_question(question_text: 'SECONDWORDS', display_mode: 'text', answer_type: 'numerical', numeric_answer: 42,
                             correct_options: [])
      file = described_class.call(questions: [question, second], summary: 'all', user: admin, include_answer_key: true)
      raw = file.io.string.b
      text = raw.scan(/<([0-9a-f]+)>/).flatten.map { |hex| [hex].pack('H*') }.join
      expect(text.scan(/Answer: (?:[A-F]|\d+)/)).to eq(['Answer: C', 'Answer: 42'])
      expect(text.index('TYPEDWORDS')).to be < text.index('Answer: C')
      expect(text.index('Answer: C')).to be < text.index('SECONDWORDS')
      expect(text.index('SECONDWORDS')).to be < text.index('Answer: 42')
      expect(text).not_to include('Answer key')
      expect(raw.scan(%r{/Type /Page\b}).size).to eq(1)
    end

    it 'prints the answers by default, and none when asked not to' do
      expect(printed(question)[:text]).to include('Answer: C')
      expect(printed(question, include_answer_key: false)[:text]).not_to include('Answer')
    end

    it 'prints no answer for a subjective question' do
      subjective = make_question(question_text: 'TYPEDWORDS', display_mode: 'text', nature: 'subjective', answer_type: 'subjective',
                                 correct_options: [])
      expect(printed(subjective, include_answer_key: true)[:text]).not_to include('Answer')
    end
  end

  describe 'the background of an image' do
    # The brightest and the darkest level in the first JPEG embedded in the file (its paper and its marks).
    def embedded_levels(pdf)
      jpeg = pdf.io.string.b[/\xFF\xD8.*\xFF\xD9/nm]
      image = Vips::Image.new_from_buffer(jpeg, '').colourspace(:b_w)
      [image.max, image.min]
    end

    it 'is pure white where a scan is off-white, and leaves dark marks dark' do
      cream = Vips::Image.black(100, 60).linear([0, 0, 0], [240, 236, 226]).cast(:uchar).copy(interpretation: :srgb)
      cream = cream.draw_rect([10, 10, 10], 30, 20, 10, 10, fill: true)
      file = Tempfile.new(['cream', '.png'])
      cream.write_to_file(file.path)
      question = make_question(question_text: 'TYPEDWORDS', display_mode: 'image')
      question.current_version.question_image.attach(io: File.open(file.path), filename: 'cream.png', content_type: 'image/png')
      paper, mark = embedded_levels(described_class.call(questions: [question.reload], summary: 'all', user: admin))
      expect(paper).to be >= 253
      expect(mark).to be < 40
    end
  end

  describe 'the paper colour of an image' do
    # A page of the given paper colour with a dark mark in the middle, as the pixel [r, g, b] of the corner and of the mark.
    def whitened(paper, mark = [30, 30, 30])
      img = Vips::Image.black(40, 40, bands: 3).new_from_image(paper)
      img = img.draw_rect(mark, 15, 15, 10, 10, fill: true)
      out = described_class.allocate.send(:whiten, img)
      [out.getpoint(2, 2).map(&:round), out.getpoint(20, 20).map(&:round)]
    end

    it 'makes a cream page pure white, with no tint left' do
      corner, mark = whitened([240, 232, 214])
      expect(corner).to eq([255, 255, 255])
      expect(mark.max).to be < 60
    end

    it 'makes a grey or milky page pure white' do
      expect(whitened([228, 228, 228]).first).to eq([255, 255, 255])
      expect(whitened([246, 246, 246]).first).to eq([255, 255, 255])
    end

    it 'leaves a white page white and a dark image dark' do
      expect(whitened([255, 255, 255]).first).to eq([255, 255, 255])
      expect(whitened([40, 40, 60]).first).to all(be < 90)
    end
  end

  it 'paints every page white, so no viewer shows its own paper colour' do
    questions = Array.new(14) { make_question(question_text: 'A question that takes some room on the page. ' * 4, display_mode: 'text') }
    raw = described_class.call(questions: questions, summary: 'all', user: admin).io.string.b
    pages = raw.scan(%r{/Type /Page\b}).size
    expect(pages).to be > 1
    expect(raw.scan('1.0 1.0 1.0 scn').size).to be >= pages
  end
end
