# rubocop:disable Layout/LineLength, Naming/MethodParameterName, RSpec/ContextWording, RSpec/LetSetup, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe Attempts::RecordResponse do
  let(:student) { create(:eng_student) }
  let(:exam_attrs) { {} }
  let(:parts) do
    [{ name: 'Physics', duration_minutes: 30, questions: [{ type: 'single', key: ['B'] }, { type: 'multiple', key: %w[A C] }, { type: 'numerical', answer: 5 }] },
     { name: 'Chemistry', duration_minutes: 30, questions: [{ type: 'single' }, { type: 'single' }] }]
  end
  let(:exam) { build_engine_exam(parts: parts, **exam_attrs) }
  let!(:roster) { roster!(exam, student) }
  let!(:attempt) { start_attempt!(exam, student, at: at_time(14, 0)) }
  let(:q) { attempt.question_order.map { |id| ExamQuestion.find(id) } }

  def record(item, at: at_time(14, 1), **)
    travel_to(at) { described_class.call(attempt: attempt.reload, items: Array.wrap(item), **) }
  end

  def item(eq, action, seq, **values) = { exam_question_id: eq.id, action: action, client_seq: seq }.merge(values)

  describe 'palette statuses' do
    it 'visit turns not_visited into not_answered and never downgrades' do
      expect(record(item(q[1], 'visit', 1)).first.response.status).to eq('not_answered')
      record(item(q[1], 'save', 2, selected_options: ['A']))
      expect(record(item(q[1], 'visit', 3)).first.response.status).to eq('answered')
    end

    it 'save with a value is answered, without a value not_answered' do
      expect(record(item(q[0], 'save', 1,
                         selected_options: ['B'])).first.response).to have_attributes(status: 'answered', selected_options: ['B'])
      expect(record(item(q[0], 'save', 2,
                         selected_options: [])).first.response).to have_attributes(status: 'not_answered', selected_options: [])
    end

    it 'mark without an answer is marked, with a stored answer answered_marked' do
      expect(record(item(q[1], 'mark', 1)).first.response.status).to eq('marked')
      record(item(q[1], 'save', 2, selected_options: ['A']))
      expect(record(item(q[1], 'mark', 3)).first.response.status).to eq('answered_marked')
    end

    it 'save_and_mark gives answered_marked with a value and marked without' do
      expect(record(item(q[0], 'save_and_mark', 1, selected_options: ['A'])).first.response.status).to eq('answered_marked')
      expect(record(item(q[1], 'save_and_mark', 2)).first.response.status).to eq('marked')
    end

    it 'clear removes the answer and keeps the marked flag as marked' do
      record(item(q[0], 'save_and_mark', 1, selected_options: ['A']))
      cleared = record(item(q[0], 'clear', 2)).first.response
      expect(cleared).to have_attributes(status: 'marked', selected_options: [])
      record(item(q[1], 'save', 3, selected_options: ['A']))
      expect(record(item(q[1], 'clear', 4)).first.response.status).to eq('not_answered')
    end

    it 'saving over a marked question removes the mark (Save & Next turns it green)' do
      record(item(q[0], 'save_and_mark', 1, selected_options: ['A']))
      expect(record(item(q[0], 'save', 2, selected_options: ['A'])).first.response.status).to eq('answered')
    end

    it 'updates the current question and last heartbeat, and logs answer events but not visits' do
      record(item(q[2], 'visit', 1), at: at_time(14, 7))
      expect(attempt.reload).to have_attributes(current_exam_question_id: q[2].id, last_heartbeat_at: at_time(14, 7))
      record(item(q[2], 'save', 2, numeric_value: '5'))
      expect(attempt.events.where(kind: 'answer').count).to eq(1)
    end
  end

  describe 'answer shape' do
    it 'requires exactly one option for single-correct' do
      expect { record(item(q[0], 'save', 1, selected_options: %w[A B])) }.to raise_error(UnprocessableError, /exactly one/)
    end

    it 'accepts several options for multiple-correct and stores them sorted and unique' do
      response = record(item(q[1], 'save', 1, selected_options: %w[c a c])).first.response
      expect(response.selected_options).to eq(%w[A C])
    end

    it 'rejects unknown option labels' do
      expect { record(item(q[0], 'save', 1, selected_options: ['E'])) }.to raise_error(UnprocessableError, /Unknown option/)
      expect { record(item(q[0], 'save', 1, selected_options: ['Z'])) }.to raise_error(UnprocessableError)
    end

    it 'takes a number for numerical questions' do
      expect(record(item(q[2], 'save', 1, numeric_value: '-3.25')).first.response.numeric_value).to eq(BigDecimal('-3.25'))
      expect { record(item(q[2], 'save', 2, numeric_value: 'abc')) }.to raise_error(UnprocessableError, /number/)
      expect { record(item(q[2], 'save', 2, numeric_value: 'NaN')) }.to raise_error(UnprocessableError)
      expect { record(item(q[2], 'save', 2, selected_options: ['A'])) }.to raise_error(UnprocessableError, /numeric_value/)
    end

    it 'does not allow numeric_value on option questions' do
      expect { record(item(q[0], 'save', 1, numeric_value: 3)) }.to raise_error(UnprocessableError, /selected_options/)
    end

    it 'rejects unknown actions, bad sequence numbers and negative time' do
      expect { record(item(q[0], 'fly', 1)) }.to raise_error(UnprocessableError)
      expect { record(item(q[0], 'visit', 0)) }.to raise_error(UnprocessableError, /client_seq/)
      expect { record(item(q[0], 'visit', 'x')) }.to raise_error(UnprocessableError)
      expect { record(item(q[0], 'visit', 1, time_spent_seconds: -4)) }.to raise_error(UnprocessableError)
    end

    it 'raises not found for a question outside the attempt' do
      foreign = build_engine_exam.exam_questions.first
      expect { record(item(foreign, 'visit', 1)) }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe 'ordering and idempotency' do
    it 'ignores a stale or repeated client_seq and returns the current response' do
      record(item(q[0], 'save', 5, selected_options: ['A']))
      stale = record(item(q[0], 'save', 3, selected_options: ['B'])).first
      repeated = record(item(q[0], 'save', 5, selected_options: ['B'])).first
      expect(stale.applied).to be(false)
      expect(repeated.applied).to be(false)
      expect(stale.response.selected_options).to eq(['A'])
      expect(attempt.responses.find_by(exam_question_id: q[0].id).client_seq).to eq(5)
    end

    it 'accumulates time spent as deltas and ignores replays' do
      record(item(q[0], 'visit', 1, time_spent_seconds: 10))
      record(item(q[0], 'save', 2, selected_options: ['A'], time_spent_seconds: 25))
      record(item(q[0], 'save', 2, selected_options: ['A'], time_spent_seconds: 25))
      expect(attempt.responses.find_by(exam_question_id: q[0].id).time_spent_seconds).to eq(35)
    end

    it 'applies a batch in client_seq order regardless of the order sent' do
      items = [item(q[0], 'save', 3, selected_options: ['B']), item(q[0], 'save', 1, selected_options: ['A']), item(q[0], 'clear', 2)]
      entries = record(items, batch: true)
      expect(entries.map(&:client_seq)).to eq([1, 2, 3])
      expect(attempt.responses.find_by(exam_question_id: q[0].id)).to have_attributes(status: 'answered', client_seq: 3,
                                                                                      selected_options: ['B'])
    end

    it 'reports per-item errors in a batch and still applies the valid items' do
      entries = record([item(q[0], 'save', 1, selected_options: ['A']), item(q[0], 'save', 2, selected_options: ['Q'])], batch: true)
      expect(entries.first).to have_attributes(applied: true, error: nil)
      expect(entries.last.error).to include(code: 'invalid_answer')
      expect(attempt.responses.find_by(exam_question_id: q[0].id).selected_options).to eq(['A'])
    end
  end

  describe 'attempt state' do
    it 'rejects writes after the attempt was submitted' do
      travel_to(at_time(14, 5)) { Attempts::Finalizer.call(attempt: attempt, reason: 'student') }
      expect { record(item(q[0], 'save', 1, selected_options: ['A']), at: at_time(14, 6)) }
        .to raise_error(ExamRuleError) { |e| expect(e.code).to eq('attempt_finished') }
    end

    it 'finalizes lazily when the time is up and then rejects the write' do
      expect { record(item(q[0], 'save', 1, selected_options: ['A']), at: at_time(15, 1)) }
        .to raise_error(ExamRuleError) { |e| expect(e.code).to eq('attempt_finished') }
      expect(attempt.reload).to have_attributes(status: 'auto_submitted', submit_reason: 'timeout')
    end

    context 'in pause mode' do
      let(:exam_attrs) { { timer_mode: 'pause', heartbeat_timeout_seconds: 30 } }

      it 'rejects answers while paused (heartbeat lost)' do
        expect { record(item(q[0], 'save', 1, selected_options: ['A']), at: at_time(14, 10)) }
          .to raise_error(ExamRuleError) { |e| expect(e.code).to eq('attempt_paused') }
        expect(attempt.reload.status).to eq('paused')
      end
    end
  end

  describe 'sequential navigation' do
    let(:exam_attrs) { { navigation: 'sequential', allow_back: false } }

    it 'allows the current question and the next one, rejects jumps and going back' do
      record(item(q[0], 'save', 1, selected_options: ['A']))
      expect { record(item(q[2], 'visit', 1)) }.to raise_error(ExamRuleError) { |e| expect(e.code).to eq('navigation_not_allowed') }
      record(item(q[1], 'visit', 1))
      expect { record(item(q[0], 'save', 2, selected_options: ['B'])) }.to raise_error(ExamRuleError) { |e|
        expect(e.code).to eq('navigation_not_allowed')
      }
      expect(record(item(q[1], 'save', 2, selected_options: ['A'])).first.applied).to be(true)
    end

    context 'when going back is allowed' do
      let(:exam_attrs) { { navigation: 'sequential', allow_back: true } }

      it 'allows earlier questions but still no forward jumps' do
        record(item(q[1], 'visit', 1))
        expect(record(item(q[0], 'save', 1, selected_options: ['A'])).first.applied).to be(true)
        expect { record(item(q[3], 'visit', 1)) }.to raise_error(ExamRuleError)
      end
    end
  end

  describe 'part rules' do
    context 'with part-wise timing' do
      let(:exam_attrs) { { part_wise_timing: true, hard_end_at: at_time(16, 0) } }

      it 'locks the next part until the previous part time is over' do
        expect { record(item(q[3], 'visit', 1), at: at_time(14, 10)) }.to raise_error(ExamRuleError) { |e|
          expect(e.code).to eq('part_locked')
        }
        expect(record(item(q[0], 'visit', 1), at: at_time(14, 10)).first.applied).to be(true)
      end

      it 'closes the part when its own time is over and opens the next' do
        expect { record(item(q[0], 'save', 1, selected_options: ['A']), at: at_time(14, 31)) }
          .to raise_error(ExamRuleError) { |e| expect(e.code).to eq('part_time_over') }
        expect(record(item(q[3], 'save', 1, selected_options: ['A']), at: at_time(14, 31)).first.applied).to be(true)
      end

      it 'reports per-part remaining seconds' do
        timing = Attempts::PartTiming.new(attempt.reload, Attempts::Clock.new(attempt, now: at_time(14, 10)))
        expect(timing.parts.map(&:status)).to eq(%w[active locked])
        expect(timing.parts.first.remaining_seconds).to eq(20 * 60)
      end
    end

    context 'with fixed part switching' do
      let(:exam_attrs) { { part_switching: 'fixed' } }

      it 'closes earlier parts once the student moves on' do
        record(item(q[0], 'save', 1, selected_options: ['A']))
        record(item(q[3], 'visit', 1))
        expect { record(item(q[1], 'save', 1, selected_options: ['A'])) }.to raise_error(ExamRuleError) { |e|
          expect(e.code).to eq('part_closed')
        }
        expect(record(item(q[4], 'visit', 1)).first.applied).to be(true)
      end
    end
  end
end
# rubocop:enable Layout/LineLength, Naming/MethodParameterName, RSpec/ContextWording, RSpec/LetSetup, RSpec/MultipleMemoizedHelpers
