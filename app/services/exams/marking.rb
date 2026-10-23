module Exams
  # Marks arithmetic shared by the exam builder.
  #   total_marks = total_questions * marks_per_question  (or the sum over parts when parts carry their own marks)
  module Marking
    module_function

    # Default marks for a question placed in `part` of `exam`.
    def question_defaults(exam, part, question = nil) # rubocop:disable Metrics/CyclomaticComplexity
      marks = part&.marks_per_question || exam.marks_per_question
      negative = exam.negative_marking ? (part&.negative_marks || exam.negative_marks) : 0
      negative = 0 if question&.answer_type_numerical? && !exam.numerical_negative
      { marks: marks, negative_marks: negative }
    end

    # What total_marks should be given the parts and per-question marks.
    def expected_total(exam)
      parts = exam.parts.to_a
      if parts.any? { |p| p.marks_per_question && p.question_count.positive? }
        parts.sum { |p| p.question_count * (p.marks_per_question || exam.marks_per_question) }
      else
        exam.total_questions * exam.marks_per_question
      end
    end

    def consistent?(exam)
      (expected_total(exam) - exam.total_marks).abs < 0.005
    end

    # Applies the "either input recalculates the other" rule after a change.
    #   given: the set of attribute names the caller supplied (:total_questions, :total_marks, :marks_per_question)
    def reconcile!(exam, given)
      if given.include?(:total_marks) && given.exclude?(:marks_per_question)
        exam.marks_per_question = (exam.total_marks / exam.total_questions).round(2) if exam.total_questions.positive?
      elsif given.intersect?(%i[total_questions marks_per_question]) && given.exclude?(:total_marks)
        exam.total_marks = expected_total(exam)
      end
    end

    # Pushes the exam/part marking down to questions whose marks were not edited by hand.
    def reapply!(exam)
      parts = exam.parts.index_by(&:id)
      exam.exam_questions.where(marks_overridden: false).includes(:question).find_each do |eq|
        defaults = question_defaults(exam, parts[eq.exam_part_id], eq.question)
        if eq.marks != defaults[:marks] || eq.negative_marks != defaults[:negative_marks]
          eq.update_columns(defaults.merge(updated_at: Time.current)) # rubocop:disable Rails/SkipsModelValidations
        end
      end
    end
  end
end
