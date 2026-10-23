# rubocop:disable RSpec/DescribeClass, RSpec/MessageSpies
require 'rails_helper'

RSpec.describe 'Attempt lifecycle (pause, resume, refresh, finalize)' do
  let(:student) { create(:eng_student) }
  let(:exam_attrs) { { timer_mode: 'pause', heartbeat_timeout_seconds: 30 } }
  let(:exam) { build_engine_exam(**exam_attrs) }
  let!(:roster) { roster!(exam, student) }
  let!(:attempt) { start_attempt!(exam, student, at: at_time(14, 0)) }

  def refresh(at) = Attempts::Refresh.call(attempt: attempt.reload, now: at, ip: '1.2.3.4', user_agent: 'UA')

  describe Attempts::Refresh do
    it 'pauses a lost heartbeat as of the last heartbeat and logs it with ip and device' do
      refresh(at_time(14, 10))
      attempt.reload
      expect(attempt.status).to eq('paused')
      expect(attempt.paused_at).to eq(at_time(14, 0))
      expect(attempt.pause_count).to eq(1)
      expect(attempt.events.pluck(:kind)).to include('heartbeat_lost', 'pause')
      expect(attempt.events.find_by(kind: 'pause')).to have_attributes(ip_address: '1.2.3.4', user_agent: 'UA')
    end

    it 'leaves a healthy attempt alone' do
      attempt.update_columns(last_heartbeat_at: at_time(14, 9, 45)) # rubocop:disable Rails/SkipsModelValidations
      refresh(at_time(14, 10))
      expect(attempt.reload.status).to eq('in_progress')
    end

    it 'finalizes with timeout at the personal end, stamping submitted_at at the deadline' do
      attempt.update_columns(last_heartbeat_at: at_time(15, 2, 50)) # rubocop:disable Rails/SkipsModelValidations
      refresh(at_time(15, 3))
      attempt.reload
      expect(attempt.status).to eq('auto_submitted')
      expect(attempt.submit_reason).to eq('timeout')
      expect(attempt.submitted_at).to eq(at_time(15, 0))
    end

    it 'finalizes with hard_end when the hard end cuts a late starter' do
      late = create(:eng_student)
      roster!(exam, late)
      late_attempt = start_attempt!(exam, late, at: at_time(14, 20))
      late_attempt.update_columns(last_heartbeat_at: at_time(15, 14, 50)) # rubocop:disable Rails/SkipsModelValidations
      described_class.call(attempt: late_attempt.reload, now: at_time(15, 16))
      expect(late_attempt.reload).to have_attributes(status: 'auto_submitted', submit_reason: 'hard_end', submitted_at: at_time(15, 15))
    end

    it 'finalizes a paused attempt at the hard end and books the open pause' do
      refresh(at_time(14, 10))
      refresh(at_time(15, 20))
      attempt.reload
      expect(attempt).to have_attributes(status: 'auto_submitted', submit_reason: 'hard_end', paused_at: nil)
      expect(attempt.submitted_at).to eq(at_time(15, 15))
      expect(attempt.total_paused_seconds).to eq(75 * 60)
    end
  end

  describe Attempts::Pause do
    it 'pauses now on an explicit request and ignores continuous mode' do
      attempt.update_columns(last_heartbeat_at: at_time(14, 4, 50)) # rubocop:disable Rails/SkipsModelValidations
      described_class.call(attempt: attempt.reload, reason: 'explicit', now: at_time(14, 5))
      expect(attempt.reload).to have_attributes(status: 'paused', paused_at: at_time(14, 5), pause_count: 1)

      exam.update!(timer_mode: 'continuous')
      other = create(:eng_student)
      roster!(exam, other)
      cont = start_attempt!(exam, other, at: at_time(14, 0))
      described_class.call(attempt: cont, reason: 'explicit', now: at_time(14, 5))
      expect(cont.reload.status).to eq('in_progress')
    end

    it 'does not pause twice' do
      described_class.call(attempt: attempt, reason: 'explicit', now: at_time(14, 5))
      described_class.call(attempt: attempt.reload, reason: 'explicit', now: at_time(14, 6))
      expect(attempt.reload.pause_count).to eq(1)
    end
  end

  describe Attempts::Resume do
    it 'restarts the clock and extends the end by the paused duration' do
      refresh(at_time(14, 10)) # paused as of 14:00 -> 60 minutes remaining
      result = described_class.call(attempt: attempt.reload, now: at_time(14, 10), ip: '5.6.7.8', user_agent: 'Phone')
      attempt.reload
      expect(result.resumed).to be(true)
      expect(attempt).to have_attributes(status: 'in_progress', paused_at: nil, total_paused_seconds: 600)
      expect(attempt.effective_end_at).to eq(at_time(15, 10))
      expect(Attempts::Clock.new(attempt, now: at_time(14, 10)).remaining_seconds).to eq(60 * 60)
      expect(attempt.events.find_by(kind: 'resume')).to have_attributes(ip_address: '5.6.7.8', user_agent: 'Phone')
    end

    it 'never extends beyond the hard end and reports the cut' do
      refresh(at_time(14, 20))
      result = described_class.call(attempt: attempt.reload, now: at_time(14, 20))
      expect(attempt.reload.effective_end_at).to eq(at_time(15, 15))
      expect(result.paused_seconds).to eq(20 * 60)
      expect(result.time_cut_seconds).to eq(5 * 60)
    end

    it 'extends past the hard end only with the explicit exception' do
      roster.update!(allow_past_hard_end: true)
      refresh(at_time(14, 20))
      described_class.call(attempt: attempt.reload, now: at_time(14, 20))
      expect(attempt.reload.effective_end_at).to eq(at_time(15, 20))
    end

    it 'credits at most max_paused_seconds, after which the timer behaves as continuous' do
      exam.update!(max_paused_seconds: 300)
      refresh(at_time(14, 10))
      described_class.call(attempt: attempt.reload, now: at_time(14, 10))
      attempt.reload
      expect(attempt.total_paused_seconds).to eq(300)
      expect(attempt.effective_end_at).to eq(at_time(15, 5))
      expect(Attempts::Clock.new(attempt, now: at_time(14, 40)).pausing_allowed?).to be(false)
      refresh(at_time(14, 40))
      expect(attempt.reload.status).to eq('in_progress')
    end

    it 'honours max_pauses' do
      exam.update!(max_pauses: 1)
      refresh(at_time(14, 10))
      described_class.call(attempt: attempt.reload, now: at_time(14, 10))
      attempt.update_columns(last_heartbeat_at: at_time(14, 10)) # rubocop:disable Rails/SkipsModelValidations
      refresh(at_time(14, 30))
      expect(attempt.reload.status).to eq('in_progress')
    end

    it 'simply returns a running attempt (continuous mode re-entry)' do
      result = described_class.call(attempt: attempt, now: at_time(14, 0, 5))
      expect(result.resumed).to be(false)
      expect(result.attempt.status).to eq('in_progress')
    end

    it 'finalizes instead of resuming when the hard end has passed' do
      refresh(at_time(14, 10))
      result = described_class.call(attempt: attempt.reload, now: at_time(15, 30))
      expect(result.resumed).to be(false)
      expect(attempt.reload.status).to eq('auto_submitted')
    end
  end

  describe Attempts::Finalizer do
    it 'is idempotent and enqueues evaluation once' do
      attempt.update_columns(last_heartbeat_at: at_time(14, 9, 59)) # rubocop:disable Rails/SkipsModelValidations
      expect(EvaluateAttemptJob).to receive(:perform_now).once.and_call_original
      first = described_class.call(attempt: attempt.reload, reason: 'student', now: at_time(14, 10))
      second = described_class.call(attempt: attempt.reload, reason: 'timeout', now: at_time(14, 20))
      expect(first.status).to eq('submitted')
      expect(second.submit_reason).to eq('student')
      expect(attempt.events.where(kind: 'submit').count).to eq(1)
      expect(attempt.reload.submitted_at).to eq(at_time(14, 10))
    end

    it 'marks forced and violation submissions as auto_submitted with the matching event' do
      described_class.call(attempt: attempt, reason: 'forced', now: at_time(14, 1))
      expect(attempt.reload).to have_attributes(status: 'auto_submitted', submit_reason: 'forced')
      expect(attempt.events.pluck(:kind)).to include('force_submit')
    end

    it 'rejects unknown reasons' do
      expect { described_class.call(attempt: attempt, reason: 'because') }.to raise_error(ArgumentError)
    end

    it 'does not evaluate demo attempts' do
      demo = build_engine_exam(is_demo: true, window_start_at: nil, window_end_at: nil, hard_login_at: nil, hard_end_at: nil)
      demo_attempt = start_attempt!(demo, student, at: at_time(14, 0))
      described_class.call(attempt: demo_attempt, reason: 'student')
      expect(demo_attempt.reload.status).to eq('submitted')
      expect(Result.where(exam_id: demo.id)).to be_empty
    end

    it 'evaluates inline in the test environment' do
      described_class.call(attempt: attempt, reason: 'student', now: at_time(14, 10))
      expect(Result.find_by(attempt_id: attempt.id)).to be_present
    end
  end
end
# rubocop:enable RSpec/DescribeClass, RSpec/MessageSpies
