require 'rails_helper'

RSpec.describe Attempts::Clock do
  let(:student) { create(:eng_student) }
  let(:exam_attrs) { {} }
  let(:exam) { build_engine_exam(**exam_attrs) }
  let!(:roster) { roster!(exam, student) }

  def clock(attempt, at) = described_class.new(attempt.reload, now: at)

  describe 'continuous mode' do
    it 'counts down from the effective end and keeps running while the student is away' do
      attempt = start_attempt!(exam, student, at: at_time(14, 0))
      expect(clock(attempt, at_time(14, 0)).remaining_seconds).to eq(3600)
      expect(clock(attempt, at_time(14, 45)).remaining_seconds).to eq(15 * 60)
      expect(clock(attempt, at_time(15, 0)).remaining_seconds).to eq(0)
      expect(clock(attempt, at_time(15, 0)).expired?).to be(true)
    end

    it 'never reports negative time and is expired at the hard end even before the personal end' do
      attempt = start_attempt!(exam, student, at: at_time(14, 20))
      expect(attempt.effective_end_at).to eq(at_time(15, 15))
      expect(clock(attempt, at_time(15, 14)).remaining_seconds).to eq(60)
      expect(clock(attempt, at_time(16, 0)).remaining_seconds).to eq(0)
    end

    it 'does not pause on a lost heartbeat' do
      attempt = start_attempt!(exam, student, at: at_time(14, 0))
      c = clock(attempt, at_time(14, 30))
      expect(c.heartbeat_lost?).to be(false)
      expect(c.paused?).to be(false)
      expect(c.remaining_seconds).to eq(30 * 60)
    end

    it 'rounds partial seconds up so remaining 0 always means expired' do
      attempt = start_attempt!(exam, student, at: at_time(14, 0))
      c = clock(attempt, at_time(14, 59) + 59.5.seconds)
      expect(c.remaining_seconds).to eq(1)
      expect(c.expired?).to be(false)
    end
  end

  describe 'pause mode' do
    let(:exam_attrs) { { timer_mode: 'pause', heartbeat_timeout_seconds: 30 } }

    it 'treats a lost heartbeat as paused as of the last heartbeat' do
      attempt = start_attempt!(exam, student, at: at_time(14, 0))
      c = clock(attempt, at_time(14, 10))
      expect(c.heartbeat_lost?).to be(true)
      expect(c.paused?).to be(true)
      expect(c.remaining_seconds).to eq(60 * 60) # clock stopped at the last heartbeat (14:00)
      expect(c.expired?).to be(false)
    end

    it 'keeps running while heartbeats arrive' do
      attempt = start_attempt!(exam, student, at: at_time(14, 0))
      attempt.update_columns(last_heartbeat_at: at_time(14, 9, 50)) # rubocop:disable Rails/SkipsModelValidations
      expect(clock(attempt, at_time(14, 10)).paused?).to be(false)
      expect(clock(attempt, at_time(14, 10)).remaining_seconds).to eq(50 * 60)
    end

    it 'cuts a paused attempt at the hard end' do
      attempt = start_attempt!(exam, student, at: at_time(14, 0))
      attempt.update_columns(status: 'paused', paused_at: at_time(14, 5)) # rubocop:disable Rails/SkipsModelValidations
      expect(clock(attempt, at_time(15, 14)).expired?).to be(false)
      expect(clock(attempt, at_time(15, 16)).expired?).to be(true)
      expect(clock(attempt, at_time(15, 16)).expiry_reason).to eq('hard_end')
    end

    it 'stops pausing once max_pauses is used up' do
      exam.update!(max_pauses: 1)
      attempt = start_attempt!(exam, student, at: at_time(14, 0))
      attempt.update_columns(pause_count: 1) # rubocop:disable Rails/SkipsModelValidations
      expect(clock(attempt, at_time(14, 10)).pausing_allowed?).to be(false)
      expect(clock(attempt, at_time(14, 10)).paused?).to be(false)
    end

    it 'stops pausing once max_paused_seconds is used up' do
      exam.update!(max_paused_seconds: 120)
      attempt = start_attempt!(exam, student, at: at_time(14, 0))
      attempt.update_columns(total_paused_seconds: 120) # rubocop:disable Rails/SkipsModelValidations
      expect(clock(attempt, at_time(14, 10)).pausing_allowed?).to be(false)
    end
  end

  describe '#grant_time!' do
    it 'extends a running attempt and records the event' do
      attempt = start_attempt!(exam, student, at: at_time(14, 0))
      travel_to(at_time(14, 30)) { described_class.new(attempt).grant_time!(minutes: 5) }
      attempt.reload
      expect(attempt.effective_end_at).to eq(at_time(15, 5))
      expect(attempt.extra_seconds).to eq(300)
      expect(attempt.events.where(kind: 'time_granted').count).to eq(1)
    end

    it 'caps at the hard end unless an explicit exception is given' do
      attempt = start_attempt!(exam, student, at: at_time(14, 10))
      travel_to(at_time(14, 30)) { described_class.new(attempt).grant_time!(minutes: 30) }
      expect(attempt.reload.effective_end_at).to eq(at_time(15, 15))
      expect(attempt.extra_seconds).to eq(5 * 60)

      travel_to(at_time(14, 31)) { described_class.new(attempt).grant_time!(minutes: 10, allow_past_hard_end: true) }
      expect(attempt.reload.effective_end_at).to eq(at_time(15, 25))
      expect(roster.reload.allow_past_hard_end).to be(true)
    end

    it 'does nothing to a finished attempt' do
      attempt = start_attempt!(exam, student, at: at_time(14, 0))
      travel_to(at_time(14, 10)) { Attempts::Finalizer.call(attempt: attempt, reason: 'student') }
      expect { described_class.new(attempt.reload).grant_time!(minutes: 5) }.not_to(change { attempt.reload.effective_end_at })
    end
  end
end
