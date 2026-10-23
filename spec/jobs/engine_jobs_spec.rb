# rubocop:disable RSpec/ContextWording, RSpec/DescribeClass
require 'rails_helper'

RSpec.describe 'Engine background jobs' do
  let(:student) { create(:eng_student) }
  let(:exam_attrs) { {} }
  let(:exam) do
    build_engine_exam(parts: [{ questions: [{ type: 'single', key: ['A'] }, { type: 'single', key: ['A'] }] }], **exam_attrs)
  end

  before { roster!(exam, student) }

  describe AttemptSweeperJob do
    it 'finalizes attempts past their end time and leaves running ones alone' do
      late = start_attempt!(exam, student, at: at_time(14, 0))
      other = create(:eng_student)
      roster!(exam, other)
      running = start_attempt!(exam, other, at: at_time(14, 25))
      travel_to(at_time(15, 1)) { described_class.perform_now }
      expect(late.reload).to have_attributes(status: 'auto_submitted', submit_reason: 'timeout', submitted_at: at_time(15, 0))
      expect(running.reload.status).to eq('in_progress')
      expect(Result.find_by(attempt_id: late.id)).to be_present
    end

    it 'finalizes everyone at the exam hard end, even with the browser closed' do
      attempt = start_attempt!(exam, student, at: at_time(14, 20))
      travel_to(at_time(15, 16)) { described_class.perform_now }
      expect(attempt.reload).to have_attributes(status: 'auto_submitted', submit_reason: 'hard_end', submitted_at: at_time(15, 15))
    end

    it 'honours an individual hard end override' do
      roster = ExamStudent.find_by(exam: exam, student: student)
      roster.update!(hard_end_override_at: at_time(14, 40), hard_login_override_at: at_time(14, 30))
      attempt = start_attempt!(exam, student, at: at_time(14, 0))
      travel_to(at_time(14, 41)) { described_class.perform_now }
      expect(attempt.reload).to have_attributes(status: 'auto_submitted', submit_reason: 'hard_end')
    end

    it 'does not touch an attempt of a student who may go past the hard end' do
      ExamStudent.find_by(exam: exam, student: student).update!(allow_past_hard_end: true)
      attempt = start_attempt!(exam, student, at: at_time(14, 20))
      expect(attempt.effective_end_at).to eq(at_time(15, 20))
      travel_to(at_time(15, 17)) { described_class.perform_now }
      expect(attempt.reload.status).to eq('in_progress')
    end

    context 'in pause mode' do
      let(:exam_attrs) { { timer_mode: 'pause', heartbeat_timeout_seconds: 30 } }

      it 'pauses attempts that lost their heartbeat' do
        attempt = start_attempt!(exam, student, at: at_time(14, 0))
        travel_to(at_time(14, 5)) { described_class.perform_now }
        expect(attempt.reload).to have_attributes(status: 'paused', paused_at: at_time(14, 0))
        expect(attempt.events.pluck(:kind)).to include('heartbeat_lost')
      end

      it 'keeps attempts with a recent heartbeat running' do
        attempt = start_attempt!(exam, student, at: at_time(14, 0))
        attempt.update_columns(last_heartbeat_at: at_time(14, 4, 50)) # rubocop:disable Rails/SkipsModelValidations
        travel_to(at_time(14, 5)) { described_class.perform_now }
        expect(attempt.reload.status).to eq('in_progress')
      end
    end
  end

  describe ResultPublisherJob do
    def evaluate_one!
      submit_with!(exam, student, { exam.exam_questions.first => ['A'] })
    end

    it 'publishes scheduled exams once their time has passed, and notifies once' do
      exam.update!(result_publish_mode: 'scheduled', result_publish_at: at_time(16, 0))
      attempt = evaluate_one!
      travel_to(at_time(15, 59)) { described_class.perform_now }
      expect(exam.reload.results_published_at).to be_nil
      travel_to(at_time(16, 1)) { described_class.perform_now }
      expect(exam.reload.results_published_at).to eq(at_time(16, 1))
      travel_to(at_time(16, 2)) { described_class.perform_now }
      expect(Notification.where(user_id: student.id, kind: 'result_published').count).to eq(1)
      expect(attempt.result.reload.rank_overall).to eq(1)
    end

    it 'does not publish manual exams' do
      evaluate_one!
      travel_to(at_time(20, 0)) { described_class.perform_now }
      expect(exam.reload.results_published_at).to be_nil
    end

    it 'publishes immediate exams right after the first result exists' do
      exam.update!(result_publish_mode: 'immediate')
      attempt = start_attempt!(exam, student, at: at_time(14, 5))
      expect(exam.reload.results_published_at).to be_nil
      travel_to(at_time(14, 20)) { Attempts::Finalizer.call(attempt: attempt, reason: 'student') }
      expect(exam.reload.results_published_at).to eq(at_time(14, 20))
      expect(Notification.where(user_id: student.id, kind: 'result_published').count).to eq(1)
    end
  end
end
# rubocop:enable RSpec/ContextWording, RSpec/DescribeClass
