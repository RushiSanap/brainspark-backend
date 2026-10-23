# rubocop:disable Layout/LineLength, RSpec/IndexedLet, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe Evaluation::RankExam do
  let(:location_a) { create(:location) }
  let(:location_b) { create(:location) }
  let(:batch_a1) { create(:batch, course: create(:course, location: location_a)) }
  let(:batch_a2) { create(:batch, course: create(:course, location: location_a)) }
  let(:batch_b1) { create(:batch, course: create(:course, location: location_b)) }
  let(:exam) do
    build_engine_exam(negative_marking: true, parts: [{ questions: Array.new(8) { { type: 'single', key: ['A'], negative: 1 } } }])
  end
  let(:eqs) { exam.exam_questions.order(:position).to_a }

  def sit(batch, right:, wrong: 0, minutes: 30)
    student = create(:eng_student, batch: batch)
    roster!(exam, student)
    answers = eqs.first(right).index_with { ['A'] }.merge(eqs.drop(right).first(wrong).index_with { ['B'] })
    submit_with!(exam, student, answers, submit_at: at_time(14, 5) + minutes.minutes)
  end

  it 'ranks overall, per location and per batch by score' do
    top = sit(batch_a1, right: 5)
    mid = sit(batch_a2, right: 3)
    low = sit(batch_b1, right: 1)
    described_class.call(exam: exam)
    expect([top, mid, low].map { |a| a.result.reload.rank_overall }).to eq([1, 2, 3])
    expect([top, mid, low].map { |a| a.result.reload.rank_location }).to eq([1, 2, 1])
    expect([top, mid, low].map { |a| a.result.reload.rank_batch }).to eq([1, 1, 1])
  end

  it 'breaks score ties by fewer wrong answers, then less time' do
    more_wrong = sit(batch_a1, right: 4, wrong: 4) # 16 - 4 = 12
    clean = sit(batch_a1, right: 3, wrong: 0)      # 12
    faster = sit(batch_a1, right: 3, wrong: 0, minutes: 10) # 12, same wrong count, less time
    described_class.call(exam: exam)
    expect([faster, clean, more_wrong].map { |a| a.result.reload.rank_overall }).to eq([1, 2, 3])
  end

  it 'lets students tied on score, wrong count and time share a rank, then skips' do
    tie1 = sit(batch_a1, right: 4)
    tie2 = sit(batch_a1, right: 4)
    third = sit(batch_a1, right: 2)
    described_class.call(exam: exam)
    expect([tie1, tie2, third].map { |a| a.result.reload.rank_overall }).to eq([1, 1, 3])
  end

  it 'computes percentile as the share of students strictly below' do
    attempts = [5, 4, 4, 2].map { |right| sit(batch_a1, right: right) }
    described_class.call(exam: exam)
    percentiles = attempts.map { |a| a.result.reload.percentile.to_f }
    expect(percentiles).to eq([75.0, 25.0, 25.0, 0.0])
  end

  it 'does not rank absent students and uses only the latest attempt of a retested student' do
    absent = create(:eng_student)
    roster!(exam, absent)
    first = sit(batch_a1, right: 5)
    other = sit(batch_a1, right: 2)
    retest_student = first.student
    ExamStudent.find_by(exam: exam, student: retest_student).update!(
      retest_attempt_number: 2, window_start_override_at: at_time(14,
                                                                  40), hard_login_override_at: at_time(15, 0), hard_end_override_at: at_time(16, 0)
    )
    second = nil
    travel_to(at_time(14, 50)) do
      second = Attempts::Start.call(student: retest_student, exam: exam, accepted_instructions: true).attempt
      Attempts::Finalizer.call(attempt: second, reason: 'student')
    end
    described_class.call(exam: exam)
    expect(Result.where(student_id: absent.id)).to be_empty
    expect(first.result.reload.rank_overall).to be_nil
    expect(second.result.reload.rank_overall).to eq(2)
    expect(other.result.reload.rank_overall).to eq(1)
  end

  it 'skips demo exams' do
    demo = build_engine_exam(is_demo: true, window_start_at: nil, window_end_at: nil, hard_login_at: nil, hard_end_at: nil)
    expect(described_class.call(exam: demo)).to eq(0)
  end

  it 'ranks inline after every attempt in the test environment' do
    a = sit(batch_a1, right: 2)
    expect(a.result.reload.rank_overall).to eq(1)
    b = sit(batch_a1, right: 4)
    expect(b.result.reload.rank_overall).to eq(1)
    expect(a.result.reload.rank_overall).to eq(2)
  end
end
# rubocop:enable Layout/LineLength, RSpec/IndexedLet, RSpec/MultipleMemoizedHelpers
