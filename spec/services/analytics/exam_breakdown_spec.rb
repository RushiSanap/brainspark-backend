# rubocop:disable Rails/SkipsModelValidations
require 'rails_helper'

# Hand-computed from AnalyticsWorld::TINY. Outcomes per student (Q1..Q5), C=+4 W=-1 U=0, Q5 is numerical (key 42):
#   S1 C C C W C = 15   S2 C C C W C = 15   S3 C C W U U = 7   S4 C C U W U = 7   S5 C W W C C = 10
#   S6 C W U C U = 7    S7 W C W C U = 6    S8 W W U C U = 2   S9 U U W C W = 2   S10 U W W C C = 6
#
# Per question (examinees N = 10):
#   Q1 6C 2W 2U  p = 0.6   Q2 5C 4W 1U  p = 0.5   Q3 2C 5W 3U  p = 0.2   Q4 6C 3W 1U  p = 0.6   Q5 4C 1W 5U  p = 0.4
# Discrimination: group size round(0.27 x 10) = 3. Upper = S1, S2, S5 (score desc, ties by attempt id);
# lower = S9, S8, S10 (score asc, ties by attempt id desc: 2, 2, then the 6s S10 before S7).
#   Q1 upper 3/3 lower 0/3 -> D = 1.0       Q2 upper 2/3 lower 0/3 -> D = 0.667    Q3 upper 2/3 lower 0/3 -> D = 0.667
#   Q4 upper 1/3 lower 3/3 -> D = -0.667    Q5 upper 3/3 lower 1/3 -> D = 0.667
RSpec.describe Analytics::ExamBreakdown do
  let!(:world) { AnalyticsWorld.tiny }
  let(:exam) { world.exam }

  def breakdown(level, filters: Analytics::Filters.new)
    described_class.call(exam: exam, level: level, filters: filters)
  end

  describe 'question level' do
    let(:items) { breakdown('question')[:items] }

    it 'counts attempted / correct / wrong / skipped and rates' do
      expect(items.map { |i| i.values_at(:attempted, :correct, :wrong, :partial, :skipped) }).to eq(
        [[8, 6, 2, 0, 2], [9, 5, 4, 0, 1], [7, 2, 5, 0, 3], [9, 6, 3, 0, 1], [5, 4, 1, 0, 5]]
      )
      expect(items.pluck(:accuracy)).to eq([75.0, 55.56, 28.57, 66.67, 80.0])
      expect(items.pluck(:attempt_rate)).to eq([80.0, 90.0, 70.0, 90.0, 50.0])
    end

    it 'computes average score and time' do
      expect(items.pluck(:avg_score)).to eq([2.2, 1.6, 0.3, 2.1, 1.5])
      # Q1: 6 correct x 30s + 2 wrong x 90s + 2 skipped x 10s = 380s over 10 students
      expect(items.first[:avg_time_seconds]).to eq(38.0)
      expect(items.first).to include(max_score: 4.0, avg_score_pct: 55.0)
    end

    it 'computes the difficulty index p = correct / examinees' do
      expect(items.pluck(:difficulty_index)).to eq([0.6, 0.5, 0.2, 0.6, 0.4])
    end

    it 'computes the discrimination index from the top and bottom 27 percent' do
      expect(items.pluck(:discrimination_index)).to eq([1.0, 0.667, 0.667, -0.667, 0.667])
    end

    it 'flags most_skipped, most_wrong and negative_discrimination' do
      expect(items.pluck(:flags)).to eq([[], [], ['most_wrong'], ['negative_discrimination'], ['most_skipped']])
      # Q3: 5 wrong of 7 attempts = 71% >= 60%.  Q5: 5 of 10 skipped = 50% >= 40%.  Q4: D < 0.
    end

    it 'marks the weakest quartile (min sample 5) as weak' do
      # eligible accuracies 75, 55.56, 28.57, 66.67, 80: ceil(25% of 5) = 2 lowest
      expect(items.pluck(:weak)).to eq([false, true, true, false, false])
    end

    it 'gives the option-wise distribution' do
      q3 = items[2][:option_distribution].to_h { |o| [o[:label], o[:count]] }
      expect(q3).to eq('A' => 2, 'B' => 2, 'C' => 2, 'D' => 1, 'skipped' => 3)
      expect(items[2][:option_distribution].find { |o| o[:label] == 'C' }).to include(correct: true, percent: 20.0)
      expect(items[2][:option_distribution].find { |o| o[:label] == 'A' }[:correct]).to be(false)
    end

    it 'buckets numerical answers' do
      expect(items[4][:option_distribution]).to eq([])
      expect(items[4][:numeric_distribution].map { |b| b.values_at(:label, :count) }).to eq([['41', 1], ['42', 4]])
    end

    it 'spreads many distinct numerical answers over five buckets' do
      numeric_eq = world.eq(5)
      Response.where(exam_question_id: numeric_eq.id).where.not(numeric_value: nil).each_with_index do |r, i|
        r.update!(numeric_value: 10 + (i * 10)) # 10, 20, 30, 40, 50
      end
      Response.where(exam_question_id: numeric_eq.id, numeric_value: nil).limit(1).update_all(numeric_value: 60)
      buckets = breakdown('question')[:items][4][:numeric_distribution]
      expect(buckets.size).to eq(5)
      expect(buckets.sum { |b| b[:count] }).to eq(6)
      expect(buckets.first).to include(from: 10.0, to: 20.0)
    end

    it 'adds the question preview payload with the key' do
      payload = items[2][:question]
      expect(payload).to include(exam_question_id: world.eq(3).id, number: 3, answer_type: 'single', correct_options: ['C'])
      expect(payload).to have_key(:question_image_url)
      expect(items[2]).to include(chapter: 'Optics', topic: 'Lenses', subject: 'Physics', part: { id: world.parts[0].id, name: 'Physics' })
      expect(items[2][:key]).to include(correct_options: ['C'], accepted_options: [])
    end

    it 'reflects a key override and the options an objection accepted' do
      world.eq(3).update!(key_override: { 'correct_options' => %w[A C] })
      item = breakdown('question')[:items][2]
      expect(item[:key]).to include(correct_options: %w[A C], original_correct_options: ['C'], accepted_options: ['A'])
      expect(item[:option_distribution].select { |o| o[:correct] }.pluck(:label)).to contain_exactly('A', 'C')
      expect(item[:key_changed]).to be(true)
    end

    it 'reports dropped responses separately' do
      Response.where(exam_question_id: world.eq(1).id).update_all(outcome: 'dropped')
      item = breakdown('question')[:items].first
      expect(item).to include(attempted: 0, dropped: 10, skipped: 0, accuracy: nil)
    end
  end

  describe 'rolled-up levels' do
    it 'rolls questions up to chapters' do
      items = breakdown('chapter')[:items].index_by { |i| i[:name] }
      expect(items.keys).to contain_exactly('Kinematics', 'Optics', 'Organic')
      expect(items['Kinematics']).to include(question_count: 2, attempted: 17, correct: 11, wrong: 6, skipped: 3, accuracy: 64.71,
                                             attempt_rate: 85.0, avg_score: 3.8, max_score: 8.0, avg_score_pct: 47.5)
      expect(items['Optics']).to include(attempted: 7, correct: 2, wrong: 5, skipped: 3, accuracy: 28.57, avg_score: 0.3)
      expect(items['Organic']).to include(attempted: 14, correct: 10, wrong: 4, skipped: 6, accuracy: 71.43, avg_score: 3.6)
      expect(items.transform_values { |i| i[:weak] }).to eq('Kinematics' => false, 'Optics' => true, 'Organic' => false)
    end

    it 'rolls up to topics, sections and parts' do
      topics = breakdown('topic')[:items]
      expect(topics.pluck(:name)).to eq(%w[Acceleration Alkanes Alkenes Lenses Velocity])
      expect(topics.find { |t| t[:name] == 'Lenses' }[:parent]).to eq('Optics')
      parts = breakdown('part')[:items]
      expect(parts.pluck(:name)).to eq(%w[Physics Chemistry])
      expect(parts.first).to include(question_count: 3, attempted: 24, correct: 13, wrong: 11, skipped: 6, accuracy: 54.17)
      expect(parts.last).to include(question_count: 2, attempted: 14, correct: 10, accuracy: 71.43)
      sections = breakdown('section')[:items]
      expect(sections.size).to eq(2)
      expect(sections.pluck(:parent)).to contain_exactly('Physics', 'Chemistry')
    end
  end

  it 'respects filters (batch B only: S5, S6, S7)' do
    data = breakdown('question', filters: Analytics::Filters.new(batch_id: world.batch(:b).id))
    expect(data[:examinees]).to eq(3)
    # Q1: S5 C, S6 C, S7 W
    expect(data[:items].first).to include(attempted: 3, correct: 2, wrong: 1, skipped: 0, difficulty_index: 0.667, accuracy: 66.67)
    expect(data[:items].first[:flags]).to eq([]) # below the minimum sample
  end

  it 'handles an exam without results' do
    Result.delete_all
    data = breakdown('chapter')
    expect(data[:examinees]).to eq(0)
    expect(data[:items].first).to include(attempted: 0, accuracy: nil, avg_score: nil, weak: false)
  end

  it 'rejects an unknown level' do
    expect { breakdown('galaxy') }.to raise_error(UnprocessableError)
  end
end
# rubocop:enable Rails/SkipsModelValidations
