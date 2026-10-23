require 'rails_helper'

RSpec.describe Analytics::ExamBreakdown, '#call' do
  it 'on the large seeded exam agrees with an independent Ruby computation of every counter, p and D' do
    big = AnalyticsWorld.large
    items = described_class.call(exam: big.exam, level: 'question')[:items]
    scores = big.results.transform_values { |r| r.score.to_f }
    n = scores.size
    ordered_top = big.attempts.keys.sort_by { |k| [-scores[k], big.attempts[k].id] }
    ordered_bottom = big.attempts.keys.sort_by { |k| [scores[k], -big.attempts[k].id] }
    group = (n * 0.27).round
    items.each_with_index do |item, qi|
      codes = big.attempts.keys.index_with { |k| AnalyticsWorld.outcomes_for(big, k)[qi] }
      expect(item[:correct]).to eq(codes.values.count('C'))
      expect(item[:wrong]).to eq(codes.values.count('W'))
      expect(item[:skipped]).to eq(codes.values.count('U'))
      upper = ordered_top.first(group).count { |k| codes[k] == 'C' } / group.to_f
      lower = ordered_bottom.first(group).count { |k| codes[k] == 'C' } / group.to_f
      expect(item[:discrimination_index]).to eq((upper - lower).round(3))
      expect(item[:difficulty_index]).to eq((codes.values.count('C') / n.to_f).round(3))
    end
  end
end
