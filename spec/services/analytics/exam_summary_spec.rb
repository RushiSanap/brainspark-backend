require 'rails_helper'

# Hand-computed from AnalyticsWorld::TINY (10 finished students, max score 20):
#   scores  S1..S10 = 15 15 7 7 10 7 6 2 2 6      sorted desc 15 15 10 7 7 7 6 6 2 2
#   mean 7.7, median (7+7)/2 = 7, population SD sqrt(184.1/10) = 4.29
#   batch A (S1-S4) 15 15 7 7, batch B (S5-S7) 10 7 6, batch C (S8-S10) 2 2 6
RSpec.describe Analytics::ExamSummary do
  let!(:world) { AnalyticsWorld.tiny(absent: 2, in_progress: 1) }
  let(:exam) { world.exam }

  def summary(**)
    described_class.call(exam: exam, **)
  end

  it 'counts the roster' do
    expect(summary[:roster]).to eq(assigned: 13, started: 11, submitted: 9, auto_submitted: 1, in_progress: 1, not_started: 2, absent: 2)
  end

  it 'only calls students absent once their hard login time has passed' do
    exam.update!(hard_login_at: 1.hour.from_now, hard_end_at: 3.hours.from_now, window_start_at: 10.minutes.ago,
                 window_end_at: 50.minutes.from_now)
    expect(summary[:roster]).to include(not_started: 2, absent: 0)
  end

  it 'computes the score statistics' do
    scores = summary[:scores]
    expect(scores).to include(participants: 10, highest: 15.0, lowest: 2.0, mean: 7.7, median: 7.0, std_dev: 4.29, max_score: 20.0)
    expect(scores[:avg_score_pct]).to eq(38.5)
    expect(scores[:avg_time_seconds]).to eq(2130.0) # (31..40 minutes) mean = 35.5 minutes
    expect(scores[:avg_accuracy]).to be_between(0, 100)
  end

  it 'builds a 10-bin histogram over 0..max_score by default' do
    hist = summary[:histogram]
    expect(hist[:bucket_width]).to eq(2.0)
    expect(hist[:buckets].size).to eq(10)
    expect(hist[:buckets].first).to eq(from: 0.0, to: 2.0, count: 0)
    counts = hist[:buckets].to_h { |b| [b[:from], b[:count]] }
    # [2,4) holds both 2s, [6,8) 6,6,7,7,7, [10,12) the 10, [14,16] (last bucket is inclusive) both 15s
    expect(counts).to include(2.0 => 2, 6.0 => 5, 10.0 => 1, 18.0 => 0, 14.0 => 2)
    expect(hist[:buckets].sum { |b| b[:count] }).to eq(10)
  end

  it 'honours a bucket_width and extends below zero for negative scores' do
    world.result_of(8).update!(score: -3)
    hist = summary(bucket_width: 5)[:histogram]
    expect(hist[:bucket_width]).to eq(5.0)
    expect(hist[:buckets].first).to include(from: -5.0, to: 0.0, count: 1)
    expect(hist[:buckets].sum { |b| b[:count] }).to eq(10)
  end

  it 'rejects an absurd bucket width' do
    expect { summary(bucket_width: 0.01) }.to raise_error(UnprocessableError, /too small/)
    expect { summary(bucket_width: 0) }.to raise_error(UnprocessableError, /greater than 0/)
  end

  it 'compares batches' do
    groups = summary(group_by: 'batch')[:comparisons].index_by { |g| g[:name] }
    expect(groups['Batch A']).to include(participants: 4, mean: 11.0, highest: 15.0, lowest: 7.0, median: 11.0, std_dev: 4.0,
                                         location: 'Pune')
    expect(groups['Batch B']).to include(participants: 3, mean: 7.67, median: 7.0, highest: 10.0, lowest: 6.0)
    expect(groups['Batch C']).to include(participants: 3, mean: 3.33, median: 2.0, highest: 6.0, lowest: 2.0)
  end

  it 'compares locations and batch types' do
    locations = summary(group_by: 'location')[:comparisons].index_by { |g| g[:name] }
    expect(locations['Pune']).to include(participants: 7, mean: 9.57)
    expect(locations['Mumbai']).to include(participants: 3, mean: 3.33)
    types = summary(group_by: 'batch_type')[:comparisons].index_by { |g| g[:name] }
    expect(types.transform_values { |g| g[:mean] }).to eq('regular' => 11.0, 'integrated' => 7.67, 'standard' => 3.33)
  end

  describe 'class and several values' do
    def participants(**filters) = summary(filters: Analytics::Filters.new(**filters))[:scores][:participants]

    it 'filters by class' do
      grade = world.batch(:a).course.grade
      expect(participants(grade_id: grade.id)).to eq(participants)
      expect(participants(grade_id: create(:grade, level: 11).id)).to eq(0)
    end

    it 'takes several values of one filter (any of them) and combines different filters (all of them)' do
      a, b, c = %i[a b c].map { |k| world.batch(k) }
      expect(participants(batch_id: "#{a.id},#{c.id}")).to eq(participants(batch_id: a.id) + participants(batch_id: c.id))
      expect(participants(batch_id: [a.id, b.id, c.id])).to eq(participants)
      locations = world.locations.values.map(&:id)
      expect(participants(location_id: locations.join(','))).to eq(participants)
      expect(participants(location_id: world.locations[:mumbai].id, batch_id: a.id)).to eq(0)
    end

    it 'echoes nothing, one value, or a list' do
      expect(Analytics::Filters.new.to_h).to eq(location_id: nil, grade_id: nil, batch_id: nil, batch_type: nil)
      expect(Analytics::Filters.new(location_id: '4', batch_type: 'regular').to_h).to include(location_id: 4, batch_type: 'regular')
      several = Analytics::Filters.new(grade_id: '1,2', batch_type: 'regular,integrated').to_h
      expect(several).to include(grade_id: [1, 2], batch_type: %w[regular integrated])
    end
  end

  it 'applies the filters to every figure' do
    data = summary(filters: Analytics::Filters.new(batch_type: 'integrated'))
    expect(data[:roster]).to include(assigned: 3, started: 3)
    expect(data[:scores]).to include(participants: 3, highest: 10.0, lowest: 6.0)
    expect(summary(filters: Analytics::Filters.new(location_id: world.locations[:mumbai].id))[:scores][:participants]).to eq(3)
    expect(summary(filters: Analytics::Filters.new(batch_id: world.batch(:a).id))[:roster]).to include(assigned: 7, absent: 2)
  end

  it 'counts only the latest finished attempt of a student (retest)' do
    first = world.attempt_of(1)
    retest = create(:an_attempt, exam: exam, student: world.student(1), attempt_number: 2)
    create(:an_result, attempt: retest, exam: exam, student: world.student(1), batch: world.batch(:a), location: world.locations[:pune],
                       score: 3, max_score: 20)
    stats = summary[:scores]
    expect(stats[:participants]).to eq(10)
    expect(stats[:highest]).to eq(15.0)
    expect(stats[:mean]).to eq(6.5) # S1 now counts as 3
    expect(first.reload.result).to be_present
  end

  it 'passes max_score through even without results' do
    Result.delete_all
    data = summary
    expect(data[:scores]).to include(participants: 0, highest: nil, max_score: 20.0)
    expect(data[:histogram]).to eq(bucket_width: nil, buckets: [])
  end

  it 'rejects unknown groupings and batch types' do
    expect { summary(group_by: 'colour') }.to raise_error(UnprocessableError)
    expect { Analytics::Filters.new(batch_type: 'Not Valid') }.to raise_error(UnprocessableError)
  end
end
