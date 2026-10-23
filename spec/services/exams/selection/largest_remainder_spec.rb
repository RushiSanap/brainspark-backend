require 'rails_helper'

RSpec.describe Exams::Selection::LargestRemainder do
  it 'splits 45 questions at 40/35/25 into 18/16/11 (the leftover goes to the largest fraction)' do
    expect(described_class.call(total: 45, weights: [40, 35, 25])).to eq([18, 16, 11])
  end

  it 'always adds up exactly' do
    [[10, [1, 1, 1]], [7, [33.3, 33.3, 33.4]], [100, [12.5, 12.5, 75]], [1, [50, 50]], [90, [10, 20, 30, 40]]].each do |total, weights|
      expect(described_class.call(total: total, weights: weights).sum).to eq(total)
    end
  end

  it 'gives ties to the earlier item' do
    expect(described_class.call(total: 1, weights: [50, 50])).to eq([1, 0])
  end

  it 'handles zero weights and totals' do
    expect(described_class.call(total: 0, weights: [1, 2])).to eq([0, 0])
    expect(described_class.call(total: 5, weights: [0, 0])).to eq([0, 0])
  end

  it 'accepts fractional percentages' do
    expect(described_class.call(total: 40, weights: [12.5, 87.5])).to eq([5, 35])
  end
end
