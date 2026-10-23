module Evaluation
  # Marks one response against one ExamQuestion. Pure: no writes.
  #
  #   Evaluation::Scorer.call(exam:, exam_question:, response:) -> Scorer::Mark(outcome:, marks:, counted:)
  #
  # Rules (see docs/api/student.md "Marking rules"):
  # - only `answered` (and `answered_marked` when exam.count_marked_answered) responses count; everything else is unattempted
  # - single:    correct +marks; wrong -negative (negative_marking); an objection may accept several keys (any one is correct)
  # - multiple:  all_or_nothing -> all correct options chosen: +marks, anything else: -negative.
  #              partial (JEE Advanced style) -> exactly the key: +marks; any wrong option chosen: -negative;
  #              only correct options chosen (a strict subset): +1 per chosen option, never more than marks - 1.
  # - numerical: correct when min <= value <= max, or |value - answer| <= 1e-6; wrong costs -negative only when the exam has
  #              negative_marking AND numerical_negative
  # - dropped_mode full_marks: everybody gets full marks (outcome 'dropped'); excluded: no marks, not counted anywhere
  class Scorer
    Mark = Struct.new(:outcome, :marks, :counted, keyword_init: true)
    TOLERANCE = BigDecimal('0.000001')

    def self.call(**) = new(**).call

    def initialize(exam:, exam_question:, response:)
      @exam = exam
      @eq = exam_question
      @response = response
    end

    def call
      return Mark.new(outcome: 'dropped', marks: BigDecimal('0'), counted: false) if @eq.dropped_mode == 'excluded'
      return Mark.new(outcome: 'dropped', marks: full_marks, counted: true) if @eq.dropped_mode == 'full_marks'
      return unattempted unless counts_as_attempted?

      case @eq.question.answer_type
      when 'single' then score_single
      when 'multiple' then score_multiple
      when 'numerical' then score_numerical
      else unattempted
      end
    end

    private

    def key = @key ||= @eq.effective_key

    def full_marks = @eq.marks.to_d

    def negative
      return BigDecimal('0') unless @exam.negative_marking

      value = @eq.negative_marks.to_d
      value.positive? ? value : @exam.negative_marks.to_d
    end

    def counts_as_attempted?
      return false unless @response.answered_value?

      @response.status == 'answered' || (@response.status == 'answered_marked' && @exam.count_marked_answered)
    end

    def unattempted = Mark.new(outcome: 'unattempted', marks: BigDecimal('0'), counted: true)

    def correct = Mark.new(outcome: 'correct', marks: full_marks, counted: true)

    def wrong(penalty = negative) = Mark.new(outcome: 'wrong', marks: -penalty, counted: true)

    def correct_options = Array(key[:correct_options]).map { |o| o.to_s.upcase }

    def chosen = @response.selected_options.map { |o| o.to_s.upcase }.uniq

    def score_single
      chosen.size == 1 && correct_options.include?(chosen.first) ? correct : wrong
    end

    def score_multiple
      picked = chosen
      key_set = correct_options
      return correct if picked.any? && picked.sort == key_set.sort
      return wrong if (picked - key_set).any? || !@exam.multiple_scheme_partial?

      partial_mark(picked.size)
    end

    def partial_mark(chosen_count)
      cap = [full_marks - 1, BigDecimal('0')].max
      Mark.new(outcome: 'partial', marks: [BigDecimal(chosen_count), cap].min, counted: true)
    end

    def score_numerical
      value = @response.numeric_value
      return unattempted if value.nil?

      if numeric_correct?(value)
        correct
      else
        wrong(@exam.numerical_negative ? negative : BigDecimal('0'))
      end
    end

    def numeric_correct?(value)
      min = key[:numeric_min]
      max = key[:numeric_max]
      return value.between?(min.to_d, max.to_d) if min && max

      answer = key[:numeric_answer]
      !answer.nil? && (value - answer.to_d).abs <= TOLERANCE
    end
  end
end
