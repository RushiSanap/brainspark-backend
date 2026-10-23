require 'rails_helper'

RSpec.describe Ocr::Parser do
  def parse(text) = described_class.call(text)

  it 'splits a stem from options written on separate lines with (A) markers' do
    result = parse("1. Which of the following is a green alga?\n(A) Chlorella\n(B) Gelidium\n(C) Porphyra\n(D) Polysiphonia")
    expect(result.stem).to eq('Which of the following is a green alga?')
    expect(result.options.map(&:label)).to eq(%w[A B C D])
    expect(result.options.map(&:text)).to eq(%w[Chlorella Gelidium Porphyra Polysiphonia])
  end

  it 'understands "A." and "A)" markers' do
    result = parse("Find the value of 2 + 2\nA. 3\nB. 4\nC. 5\nD. 6")
    expect(result.options.map(&:to_h)).to eq([{ label: 'A', body_text: '3' }, { label: 'B', body_text: '4' },
                                              { label: 'C', body_text: '5' }, { label: 'D', body_text: '6' }])
    expect(parse("Pick one\nA) red\nB) blue").options.map(&:text)).to eq(%w[red blue])
  end

  it 'reads options that share a line' do
    result = parse("The value of x is\n(A) 1 (B) 2 (C) 3 (D) 4")
    expect(result.stem).to eq('The value of x is')
    expect(result.options.map(&:text)).to eq(%w[1 2 3 4])
  end

  it 'maps numeric markers (1)-(4) to A-D and joins wrapped option lines' do
    result = parse("Q2. Which is a gas?\n(1) Hydrogen\nat room temp\n(2) Iron\n(3) Gold")
    expect(result.stem).to eq('Which is a gas?')
    expect(result.options.map(&:label)).to eq(%w[A B C])
    expect(result.options.first.text).to eq('Hydrogen at room temp')
  end

  it 'accepts lowercase (a) (b) markers' do
    expect(parse("Stem\n(a) one\n(b) two").options.map(&:label)).to eq(%w[A B])
  end

  it 'returns no options when the markers do not start at A or are not ascending' do
    expect(parse("Stem\nB. x\nC. y").options).to be_empty
    expect(parse('Dr. A. Smith wrote a long book').options).to be_empty
  end

  it 'does not treat a question number or a single marker as options' do
    result = parse('1. What is 2 + 2?')
    expect(result.options).to be_empty
    expect(result.stem).to eq('What is 2 + 2?')
    expect(parse("Stem\nA. only one").options).to be_empty
  end

  it 'uses the last ascending run when the stem mentions A. or (A)' do
    result = parse("Consider (A) and (B) in the figure. Which is larger?\n(A) first\n(B) second\n(C) third")
    expect(result.options.map(&:text)).to eq(%w[first second third])
  end

  it 'copes with blank input' do
    expect(parse(nil)).to have_attributes(stem: '', options: [])
  end
end
