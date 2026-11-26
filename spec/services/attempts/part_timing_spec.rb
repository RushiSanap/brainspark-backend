require 'rails_helper'

RSpec.describe Attempts::PartTiming do
  # Physics and Chemistry share one 90-minute timer; Maths has its own 60 minutes.
  let(:parts) do
    [ExamPart.new(id: 1, name: 'Physics', duration_minutes: 90, shares_timer: false),
     ExamPart.new(id: 2, name: 'Chemistry', duration_minutes: nil, shares_timer: true),
     ExamPart.new(id: 3, name: 'Maths', duration_minutes: 60, shares_timer: false)]
  end
  let(:exam) { double(parts: parts, part_wise_timing: true) }
  let(:attempt) { double(exam: exam, base_duration_seconds: 150 * 60, extra_seconds: 0) }

  def timing_at(elapsed)
    clock = double(elapsed_active_seconds: elapsed, remaining_seconds: (150 * 60) - elapsed)
    described_class.new(attempt, clock)
  end

  describe '.timing_blocks' do
    it 'joins a part that shares its timer to the part above it' do
      blocks = ExamPart.timing_blocks(parts)
      expect(blocks.map { |block| block.map(&:name) }).to eq([%w[Physics Chemistry], %w[Maths]])
    end

    it 'keeps a part on its own when it does not share' do
      expect(ExamPart.timing_blocks(parts.reject(&:shares_timer)).map { |b| b.map(&:name) }).to eq([%w[Physics], %w[Maths]])
    end
  end

  it 'gives the shared parts the same status and clock as their block' do
    entries = timing_at(600).parts
    expect(entries.map(&:status)).to eq(%w[active active locked])
    expect(entries.first.remaining_seconds).to eq(entries.second.remaining_seconds)
    expect(entries.first.remaining_seconds).to eq((90 * 60) - 600)
  end

  it 'unlocks the next block once the shared timer is over' do
    entries = timing_at((90 * 60) + 1).parts
    expect(entries.map(&:status)).to eq(%w[over over active])
    expect(entries.last.remaining_seconds).to eq((60 * 60) - 1)
  end

  it 'keeps a part with its own timer behaving as before' do
    parts.each { |p| p.shares_timer = false }
    expect(timing_at(0).parts.map(&:status)).to eq(%w[active locked locked])
  end
end
