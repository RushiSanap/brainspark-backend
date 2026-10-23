require 'rails_helper'

RSpec.describe Attempts::Start do
  let(:exam) { build_engine_exam(parts: [{ name: 'Physics', questions: Array.new(4) { { type: 'single', key: ['A'] } } }]) }
  let(:student) { create(:eng_student) }

  before { roster!(exam, student) }

  def start(at:, student: self.student, exam: self.exam, accepted: true)
    travel_to(at) { described_class.call(student: student, exam: exam, accepted_instructions: accepted) }
  end

  describe 'end time (requirements 8.2: window 14:00-15:00, 60 min, hard login 14:30, hard end 15:15)' do
    it 'ends 15:00 when starting at 14:00' do
      expect(start(at: at_time(14, 0)).attempt.effective_end_at).to eq(at_time(15, 0))
    end

    it 'ends 15:10 when starting at 14:10' do
      expect(start(at: at_time(14, 10)).attempt.effective_end_at).to eq(at_time(15, 10))
    end

    it 'is cut at the hard end 15:15 when starting at 14:20' do
      expect(start(at: at_time(14, 20)).attempt.effective_end_at).to eq(at_time(15, 15))
    end

    it 'rejects a start at 14:35, after the hard login' do
      expect { start(at: at_time(14, 35)) }.to raise_error(ExamRuleError) { |e| expect(e.code).to eq('login_closed') }
    end

    it 'rejects a start before the window opens' do
      expect { start(at: at_time(13, 59)) }.to raise_error(ExamRuleError) { |e| expect(e.code).to eq('not_started_yet') }
    end

    it 'adds profile extra time and compensatory minutes, still cut at the hard end' do
      slow = create(:eng_student, extra_time_percent: 25)
      roster!(exam, slow, compensatory_minutes: 5)
      attempt = start(at: at_time(14, 0), student: slow).attempt
      expect(attempt.extra_seconds).to eq((15 * 60) + (5 * 60))
      expect(attempt.effective_end_at).to eq(at_time(15, 20).then { |t| [t, at_time(15, 15)].min })
    end

    it 'allows going past the hard end only with the explicit exception' do
      other = create(:eng_student)
      roster!(exam, other, allow_past_hard_end: true)
      expect(start(at: at_time(14, 20), student: other).attempt.effective_end_at).to eq(at_time(15, 20))
    end

    it 'honours per-student window overrides' do
      other = create(:eng_student)
      roster!(exam, other, window_start_override_at: at_time(16, 0), hard_login_override_at: at_time(16, 30),
                           hard_end_override_at: at_time(17, 15))
      expect { start(at: at_time(14, 10), student: other) }.to raise_error(ExamRuleError)
      expect(start(at: at_time(16, 10), student: other).attempt.effective_end_at).to eq(at_time(17, 10))
    end
  end

  describe 'rules' do
    it 'requires the accepted_instructions flag' do
      expect { start(at: t0 + 1.minute, accepted: false) }.to raise_error(UnprocessableError)
    end

    it 'requires the student to be on the roster' do
      stranger = create(:eng_student)
      expect { start(at: t0 + 1.minute, student: stranger) }.to raise_error(ExamRuleError) { |e| expect(e.code).to eq('not_on_roster') }
    end

    it 'rejects cancelled and draft exams' do
      exam.update_columns(status: 'cancelled') # rubocop:disable Rails/SkipsModelValidations
      expect { start(at: t0 + 1.minute) }.to raise_error(ExamRuleError) { |e| expect(e.code).to eq('exam_cancelled') }
      exam.update_columns(status: 'draft') # rubocop:disable Rails/SkipsModelValidations
      expect { start(at: t0 + 1.minute) }.to raise_error(ExamRuleError) { |e| expect(e.code).to eq('exam_not_published') }
    end

    it 'is idempotent while an attempt is open (resume path)' do
      first = start(at: t0 + 1.minute)
      second = start(at: t0 + 2.minutes)
      expect(second.resumed).to be(true)
      expect(second.attempt.id).to eq(first.attempt.id)
      expect(Attempt.count).to eq(1)
    end

    it 'refuses a second attempt after submitting' do
      attempt = start(at: t0 + 1.minute).attempt
      travel_to(t0 + 10.minutes) { Attempts::Finalizer.call(attempt: attempt, reason: 'student') }
      expect { start(at: t0 + 11.minutes) }.to raise_error(ExamRuleError) { |e| expect(e.code).to eq('already_attempted') }
    end

    it 'allows a retest when staff granted one' do
      attempt = start(at: t0 + 1.minute).attempt
      travel_to(t0 + 10.minutes) { Attempts::Finalizer.call(attempt: attempt, reason: 'forced') }
      ExamStudent.find_by(exam: exam, student: student).update!(retest_attempt_number: 2)
      second = start(at: t0 + 12.minutes)
      expect(second.attempt.attempt_number).to eq(2)
      expect(ExamStudent.find_by(exam: exam, student: student).retest_attempt_number).to be_nil
    end

    it 'refuses an exam without questions' do
      empty = create(:eng_exam)
      roster!(empty, student)
      expect { start(at: t0 + 1.minute, exam: empty) }.to raise_error(ExamRuleError) { |e| expect(e.code).to eq('exam_has_no_questions') }
    end

    it 'lets any student start a demo exam any time, repeatedly, without a roster entry' do
      demo = build_engine_exam(is_demo: true, window_start_at: nil, window_end_at: nil, hard_login_at: nil, hard_end_at: nil)
      first = start(at: Time.zone.local(2030, 1, 1), exam: demo)
      expect(first.attempt.effective_end_at).to eq(Time.zone.local(2030, 1, 1, 1, 0))
      travel_to(Time.zone.local(2030, 1, 1, 0, 10)) { Attempts::Finalizer.call(attempt: first.attempt, reason: 'student') }
      second = start(at: Time.zone.local(2030, 1, 2), exam: demo)
      expect(second.attempt.attempt_number).to eq(2)
    end
  end

  describe 'attempt setup' do
    let(:exam) do
      build_engine_exam(shuffle_questions: true, shuffle_options: true, parts: [
                          { name: 'Physics', questions: Array.new(8) { { type: 'single', option_mode: 'separate' } } },
                          { name: 'Chemistry', questions: Array.new(8) { { type: 'single', option_mode: 'in_image' } } }
                        ])
    end

    it 'creates one not_visited response per question, the first one visited, and logs the start event' do
      attempt = start(at: t0 + 1.minute).attempt
      expect(attempt.responses.count).to eq(16)
      expect(attempt.responses.where(status: 'not_visited').count).to eq(15)
      expect(attempt.responses.find_by(exam_question_id: attempt.question_order.first).status).to eq('not_answered')
      expect(attempt.current_exam_question_id).to eq(attempt.question_order.first)
      expect(attempt.events.pluck(:kind)).to eq(['start'])
    end

    it 'shuffles within each part only, keeps parts in order, and stores the order' do
      attempt = start(at: t0 + 1.minute).attempt
      parts = exam.parts.to_a
      physics = parts[0].exam_questions.pluck(:id)
      chemistry = parts[1].exam_questions.pluck(:id)
      expect(attempt.question_order.first(8)).to match_array(physics)
      expect(attempt.question_order.last(8)).to match_array(chemistry)
      expect(attempt.question_order.first(8)).not_to eq(physics.sort_by { |id| exam.exam_questions.find(id).position })
    end

    it 'shuffles options only for separately entered options and stores them per question' do
      attempt = start(at: t0 + 1.minute).attempt
      separate_ids = exam.parts.first.exam_questions.pluck(:id).map(&:to_s)
      expect(attempt.option_orders.keys).to match_array(separate_ids)
      expect(attempt.option_orders.values).to all(match_array(%w[A B C D]))
    end

    it 'gives a deterministic order for the same student/exam/attempt number but different students different orders' do
      a = Attempts::QuestionOrder.call(exam: exam, student: student, attempt_number: 1)
      b = Attempts::QuestionOrder.call(exam: exam, student: student, attempt_number: 1)
      other = create(:eng_student)
      c = Attempts::QuestionOrder.call(exam: exam, student: other, attempt_number: 1)
      expect(a).to eq(b)
      expect(a.first).not_to eq(c.first)
    end

    it 'keeps the exam order when shuffling is off' do
      plain = build_engine_exam(parts: [{ questions: Array.new(5) { { type: 'single' } } }])
      roster!(plain, student)
      attempt = start(at: t0 + 1.minute, exam: plain).attempt
      expect(attempt.question_order).to eq(plain.exam_questions.order(:position).pluck(:id))
    end
  end
end
