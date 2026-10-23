require 'rails_helper'

RSpec.describe Ocr::LatexHeuristics do
  def convert(text) = described_class.call(text)

  it 'wraps exponents' do
    expect(convert('If x^2 + y^3 = 1')).to eq('If x^{2} + y^{3} = 1')
    expect(convert('10^-3 and e^x')).to eq('10^{-3} and e^{x}')
    expect(convert('(a+b)^2')).to eq('(a+b)^{2}')
  end

  it 'leaves already braced exponents alone' do
    expect(convert('x^{2}')).to eq('x^{2}')
  end

  it 'converts square roots' do
    expect(convert('sqrt(x+1)')).to eq('\sqrt{x+1}')
    expect(convert('√9 + √x')).to eq('\sqrt{9} + \sqrt{x}')
  end

  it 'converts simple numeric fractions only' do
    expect(convert('Find 3/4 of 20')).to eq('Find \frac{3}{4} of 20')
    expect(convert('on 12/05/2023')).to eq('on 12/05/2023')
    expect(convert('speed in m/s and and/or')).to eq('speed in m/s and and/or')
  end

  it 'wraps obvious chemical formulas' do
    expect(convert('Water is H2O and CO2 and H2SO4')).to eq('Water is \ce{H2O} and \ce{CO2} and \ce{H2SO4}')
    expect(convert('Add NaCl and HCl')).to eq('Add \ce{NaCl} and \ce{HCl}')
    expect(convert('Gas O2 is vital')).to eq('Gas \ce{O2} is vital')
  end

  it 'does not touch ordinary words, labels or model numbers' do
    text = 'Option A4 paper, B2 level, Q1 He said No. Is It OK in 2024?'
    expect(convert(text)).to eq(text)
  end

  it 'is idempotent' do
    once = convert('x^2 and H2O and 1/2 and sqrt(4)')
    expect(convert(once)).to eq(once)
  end
end
