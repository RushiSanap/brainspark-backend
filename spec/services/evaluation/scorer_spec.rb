# rubocop:disable RSpec/ContextWording, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe Evaluation::Scorer do
  let(:exam_attrs) { {} }
  let(:specs) { [{ type: 'single', key: ['B'], marks: 4, negative: 1 }] }
  let(:exam) { build_engine_exam(parts: [{ questions: specs }], **exam_attrs) }
  let(:eq) { exam.exam_questions.first }
  let(:student) { create(:eng_student) }
  let(:attempt) { start_attempt!(exam.tap { |e| roster!(e, student) }, student) }

  def mark(options: [], numeric: nil, status: 'answered')
    response = attempt.responses.find_by!(exam_question_id: eq.id)
    response.update!(selected_options: Array(options), numeric_value: numeric, status: status)
    described_class.call(exam: exam, exam_question: eq.reload, response: response)
  end

  context 'single correct with negative marking' do
    let(:exam_attrs) { { negative_marking: true } }
    let(:specs) { [{ type: 'single', key: ['B'], marks: 4, negative: 1 }] }

    it 'awards +marks for the right option' do
      expect(mark(options: ['B'])).to have_attributes(outcome: 'correct', marks: 4)
    end

    it 'deducts the negative for a wrong option' do
      expect(mark(options: ['C'])).to have_attributes(outcome: 'wrong', marks: -1)
    end

    it 'gives 0 when unattempted, marked without answer or not visited' do
      expect(mark(status: 'not_answered')).to have_attributes(outcome: 'unattempted', marks: 0)
      expect(mark(status: 'marked')).to have_attributes(outcome: 'unattempted', marks: 0)
      expect(mark(status: 'not_visited')).to have_attributes(outcome: 'unattempted', marks: 0)
    end

    it 'falls back to the exam-level negative marks when the question carries none' do
      eq.update!(negative_marks: 0)
      exam.update!(negative_marks: 2)
      expect(mark(options: ['A'])).to have_attributes(marks: -2)
    end
  end

  context 'without negative marking' do
    it 'never deducts' do
      expect(mark(options: ['C'])).to have_attributes(outcome: 'wrong', marks: 0)
    end
  end

  describe 'answered and marked for review' do
    let(:exam_attrs) { { count_marked_answered: true } }

    it 'counts by default' do
      expect(mark(options: ['B'], status: 'answered_marked')).to have_attributes(outcome: 'correct', marks: 4)
    end

    it 'does not count when the exam says so' do
      exam.update!(count_marked_answered: false)
      expect(mark(options: ['B'], status: 'answered_marked')).to have_attributes(outcome: 'unattempted', marks: 0)
    end
  end

  describe 'multiple correct' do
    let(:specs) { [{ type: 'multiple', key: %w[A B C], marks: 4, negative: 2 }] }

    context 'all or nothing' do
      let(:exam_attrs) { { multiple_scheme: 'all_or_nothing', negative_marking: true } }

      it 'pays only for the exact set' do
        expect(mark(options: %w[A B C])).to have_attributes(outcome: 'correct', marks: 4)
        expect(mark(options: %w[A B])).to have_attributes(outcome: 'wrong', marks: -2)
        expect(mark(options: %w[A B D])).to have_attributes(outcome: 'wrong', marks: -2)
      end
    end

    context 'partial (JEE Advanced style)' do
      let(:exam_attrs) { { multiple_scheme: 'partial', negative_marking: true } }

      it 'gives full marks for all correct options' do
        expect(mark(options: %w[C B A])).to have_attributes(outcome: 'correct', marks: 4)
      end

      it 'gives +1 per correct option when no wrong option is chosen' do
        expect(mark(options: %w[A B])).to have_attributes(outcome: 'partial', marks: 2)
        expect(mark(options: ['C'])).to have_attributes(outcome: 'partial', marks: 1)
      end

      it 'penalises any wrong option, even alongside correct ones' do
        expect(mark(options: %w[A B D])).to have_attributes(outcome: 'wrong', marks: -2)
        expect(mark(options: ['D'])).to have_attributes(outcome: 'wrong', marks: -2)
      end

      it 'does not penalise wrong options when negative marking is off' do
        exam.update!(negative_marking: false)
        expect(mark(options: %w[A D])).to have_attributes(outcome: 'wrong', marks: 0)
      end

      it 'caps partial credit at marks - 1' do
        eq.update!(marks: 2)
        expect(mark(options: %w[A B])).to have_attributes(outcome: 'partial', marks: 1)
      end
    end
  end

  describe 'numerical' do
    context 'with an exact answer' do
      let(:specs) { [{ type: 'numerical', answer: 12.5, marks: 4, negative: 1 }] }
      let(:exam_attrs) { { negative_marking: true, numerical_negative: false } }

      it 'matches within the tolerance' do
        expect(mark(numeric: BigDecimal('12.5'))).to have_attributes(outcome: 'correct', marks: 4)
        expect(mark(numeric: BigDecimal('12.5000004'))).to have_attributes(outcome: 'correct')
        expect(mark(numeric: BigDecimal('12.6'))).to have_attributes(outcome: 'wrong')
      end

      it 'has no negative marking unless numerical_negative is on' do
        expect(mark(numeric: BigDecimal('1'))).to have_attributes(outcome: 'wrong', marks: 0)
        exam.update!(numerical_negative: true)
        expect(mark(numeric: BigDecimal('1'))).to have_attributes(outcome: 'wrong', marks: -1)
      end
    end

    context 'with an accepted range' do
      let(:specs) { [{ type: 'numerical', min: 3.1, max: 3.2, marks: 4 }] }

      it 'accepts values inside the range, boundaries included' do
        expect(mark(numeric: BigDecimal('3.1'))).to have_attributes(outcome: 'correct')
        expect(mark(numeric: BigDecimal('3.15'))).to have_attributes(outcome: 'correct')
        expect(mark(numeric: BigDecimal('3.2'))).to have_attributes(outcome: 'correct')
        expect(mark(numeric: BigDecimal('3.21'))).to have_attributes(outcome: 'wrong')
        expect(mark(numeric: BigDecimal('3.09'))).to have_attributes(outcome: 'wrong')
      end
    end
  end

  describe 'dropped questions' do
    let(:exam_attrs) { { negative_marking: true } }

    it 'gives everybody full marks for full_marks, even unattempted ones' do
      eq.update!(dropped_mode: 'full_marks')
      expect(mark(options: ['D'])).to have_attributes(outcome: 'dropped', marks: 4, counted: true)
      expect(mark(status: 'not_visited')).to have_attributes(outcome: 'dropped', marks: 4)
    end

    it 'removes excluded questions from scoring' do
      eq.update!(dropped_mode: 'excluded')
      expect(mark(options: ['B'])).to have_attributes(outcome: 'dropped', marks: 0, counted: false)
    end
  end

  describe 'answer key overrides' do
    let(:exam_attrs) { { negative_marking: true } }

    it 'uses the objection-driven override and accepts several keys' do
      eq.update!(key_override: { 'correct_options' => %w[B D] })
      expect(mark(options: ['D'])).to have_attributes(outcome: 'correct', marks: 4)
      expect(mark(options: ['B'])).to have_attributes(outcome: 'correct')
      expect(mark(options: ['A'])).to have_attributes(outcome: 'wrong')
    end
  end
end
# rubocop:enable RSpec/ContextWording, RSpec/MultipleMemoizedHelpers
