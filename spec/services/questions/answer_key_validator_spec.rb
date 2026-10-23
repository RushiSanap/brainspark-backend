require 'rails_helper'

RSpec.describe Questions::AnswerKeyValidator do
  def check(**)
    described_class.call(answer_type: 'single', option_count: 4, correct_options: [], has_content: true, **)
  end

  describe 'single correct' do
    it 'passes with exactly one option inside the option count' do
      expect(check(correct_options: ['B'])).to be_empty
    end

    it 'fails when no option is chosen' do
      expect(check).to include(/exactly 1/)
    end

    it 'fails with more than one option' do
      expect(check(correct_options: %w[A B])).to include(/exactly 1 correct option/)
    end

    it 'fails when the option is outside option_count' do
      expect(check(correct_options: ['E'], option_count: 4)).to include(/outside the 4 options/)
      expect(check(correct_options: ['E'], option_count: 5)).to be_empty
    end

    it 'is lenient about an empty key when not strict (drafts)' do
      expect(check(strict: false)).to be_empty
      expect(check(strict: false, correct_options: %w[A B])).to include(/exactly 1/)
    end
  end

  describe 'multiple correct' do
    it 'needs at least one option' do
      expect(check(answer_type: 'multiple')).to include(/at least 1/)
      expect(check(answer_type: 'multiple', correct_options: %w[A C D])).to be_empty
    end

    it 'rejects duplicates and labels outside the options' do
      expect(check(answer_type: 'multiple', correct_options: %w[A A])).to include(/duplicates/)
      expect(check(answer_type: 'multiple', correct_options: %w[A F])).to include(/outside/)
    end
  end

  describe 'numerical' do
    it 'accepts an exact value or a range' do
      expect(check(answer_type: 'numerical', numeric_answer: BigDecimal('3.5'))).to be_empty
      expect(check(answer_type: 'numerical', numeric_min: BigDecimal(2), numeric_max: BigDecimal(3))).to be_empty
      expect(check(answer_type: 'numerical', numeric_min: BigDecimal(2), numeric_max: BigDecimal(2))).to be_empty
    end

    it 'rejects a missing answer, an inverted range, half a range and both forms' do
      expect(check(answer_type: 'numerical')).to include(/Enter the numerical answer/)
      expect(check(answer_type: 'numerical', numeric_min: BigDecimal(5), numeric_max: BigDecimal(1))).to include(/must not exceed/)
      expect(check(answer_type: 'numerical', numeric_min: BigDecimal(5))).to include(/both a minimum and a maximum/)
      expect(check(answer_type: 'numerical', numeric_answer: BigDecimal(1), numeric_min: BigDecimal(0),
                   numeric_max: BigDecimal(2))).to include(/not both/)
    end

    it 'allows an unfinished numerical key when not strict' do
      expect(check(answer_type: 'numerical', strict: false)).to be_empty
    end
  end

  describe 'separate options' do
    let(:full) { %w[A B C D].map { |l| { label: l, body_text: "text #{l}" } } }

    it 'needs text or an image for every option' do
      expect(check(option_mode: 'separate', correct_options: ['A'], options: full)).to be_empty
      expect(check(option_mode: 'separate', correct_options: ['A'], options: full.first(2))).to include(/option C, D/)
      with_image = full.first(3) + [{ label: 'D', body_text: nil, has_image: true }]
      expect(check(option_mode: 'separate', correct_options: ['A'], options: with_image)).to be_empty
      blank = full.first(3) + [{ label: 'D', body_text: ' ' }]
      expect(check(option_mode: 'separate', correct_options: ['A'], options: blank)).to include(/option D/)
    end

    it 'does not require options for in_image mode' do
      expect(check(option_mode: 'in_image', correct_options: ['A'])).to be_empty
    end
  end

  describe 'subjective' do
    it 'needs no key' do
      expect(check(answer_type: 'subjective')).to be_empty
    end
  end

  it 'requires question content when strict' do
    expect(check(correct_options: ['A'], has_content: false)).to include(/question image or question text/)
    expect(check(correct_options: ['A'], has_content: false, strict: false)).to be_empty
  end

  it 'rejects unknown answer types' do
    expect(check(answer_type: 'essay')).to eq(['Answer type is not valid.'])
  end
end
