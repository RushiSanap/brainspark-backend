# rubocop:disable Layout/LineLength
require 'rails_helper'

RSpec.describe Exams::Selection::Plan do
  def spec_for(overrides = {})
    Exams::Selection::Normalizer.call({ part_id: 1, count: 45, scope: { level: 'subject', ids: [1] } }.merge(overrides))
  end

  def needs(plan)
    plan.cells.to_h { |c| [c.key, c.need] }
  end

  it 'turns 45 questions across three chapters at 40/35/25 into 18/16/11' do
    spec = spec_for(distribution: { level: 'chapter', mode: 'percent',
                                    items: [{ id: 1, value: 40 }, { id: 2, value: 35 }, { id: 3, value: 25 }] })
    expect(needs(described_class.new(spec: spec, total: 45))).to eq('chapter:1' => 18, 'chapter:2' => 16, 'chapter:3' => 11)
  end

  it 'uses counts and sends the remainder to an "other" slice' do
    spec = spec_for(count: 25, distribution: { level: 'chapter', mode: 'count', items: [{ id: 1, value: 10 }, { id: 2, value: 5 }] })
    plan = described_class.new(spec: spec, total: 25)
    expect(needs(plan)).to eq('chapter:1' => 10, 'chapter:2' => 5, 'scope~other_chapter' => 10)
    other = plan.cells.last
    expect(other.other).to eq(level: 'chapter', ids: [1, 2])
  end

  it 'scales counts down (with a warning) when they exceed what is needed' do
    spec = spec_for(count: 10, distribution: { level: 'chapter', mode: 'count', items: [{ id: 1, value: 10 }, { id: 2, value: 10 }] })
    plan = described_class.new(spec: spec, total: 10)
    expect(needs(plan).values).to eq([5, 5])
    expect(plan.warnings.first).to include('scaled down')
  end

  it 'nests a topic split inside a chapter' do
    spec = spec_for(count: 20, distribution: { level: 'chapter', mode: 'count', items: [
                      { id: 1, value: 12,
                        children: { level: 'topic', mode: 'percent', items: [{ id: 11, value: 50 }, { id: 12, value: 25 }] } },
                      { id: 2, value: 8 }
                    ] })
    plan = described_class.new(spec: spec, total: 20)
    expect(needs(plan)).to eq('topic:11' => 6, 'topic:12' => 3, 'chapter:1~other_topic' => 3, 'chapter:2' => 8)
    expect(plan.total_need).to eq(20)
  end

  describe 'difficulty mix' do
    it 'splits a single cell by percent with exact totals' do
      spec = spec_for(count: 45, difficulty_mix: { mode: 'percent', easy: 30, medium: 50, hard: 20 })
      expect(needs(described_class.new(spec: spec, total: 45))).to eq('scope|easy' => 14, 'scope|medium' => 22, 'scope|hard' => 9)
    end

    it 'keeps every difficulty total exact across cells (counts)' do
      spec = spec_for(count: 30, distribution: { level: 'chapter', mode: 'count', items: [{ id: 1, value: 10 }, { id: 2, value: 10 }, { id: 3, value: 10 }] },
                      difficulty_mix: { mode: 'count', easy: 9, medium: 15, hard: 6 })
      cells = described_class.new(spec: spec, total: 30).cells
      expect(cells.group_by(&:difficulty).transform_values { |l| l.sum(&:need) }).to eq('easy' => 9, 'medium' => 15, 'hard' => 6)
      expect(cells.group_by { |c| c.leaf[:id] }.transform_values { |l| l.sum(&:need) }).to eq(1 => 10, 2 => 10, 3 => 10)
    end

    it 'leaves the remainder unconstrained when the mix adds up to less' do
      spec = spec_for(count: 10, difficulty_mix: { mode: 'count', hard: 3 })
      expect(needs(described_class.new(spec: spec, total: 10))).to eq('scope|hard' => 3, 'scope' => 7)
    end
  end

  it 'splits by answer type mix on top of difficulty' do
    spec = spec_for(count: 25, filters: { answer_type_mix: { single: 20, numerical: 5 } })
    expect(needs(described_class.new(spec: spec, total: 25))).to eq('scope|single' => 20, 'scope|numerical' => 5)
  end

  describe 'whole_exam basis' do
    it 'subtracts questions already in the part from each slice' do
      spec = spec_for(count: 18, distribution: { level: 'chapter', mode: 'percent', items: [{ id: 1, value: 40 }, { id: 2, value: 60 }] })
      existing = Array.new(6) { |i| Exams::Selection::Candidate.new(i, 1, 1, 1, 11, 'easy', 'single', 0, nil) }
      plan = described_class.new(spec: spec, total: 18, existing: existing, cap: 12)
      expect(needs(plan)).to eq('chapter:1' => 1, 'chapter:2' => 11)
      expect(plan.total_need).to eq(12)
    end
  end
end
# rubocop:enable Layout/LineLength
