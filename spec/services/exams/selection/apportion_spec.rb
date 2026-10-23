require 'rails_helper'

RSpec.describe Exams::Selection::Apportion do
  it 'fills a table with exact row and column totals' do
    table = described_class.matrix(row_totals: [10, 5], col_totals: [6, 6, 3])
    expect(table.map(&:sum)).to eq([10, 5])
    expect(table.transpose.map(&:sum)).to eq([6, 6, 3])
  end

  it 'stays close to the proportional table' do
    table = described_class.matrix(row_totals: [20, 20], col_totals: [10, 20, 10])
    expect(table).to eq([[5, 10, 5], [5, 10, 5]])
  end

  it 'rejects totals that do not match' do
    expect { described_class.matrix(row_totals: [3], col_totals: [4]) }.to raise_error(ArgumentError)
  end
end
