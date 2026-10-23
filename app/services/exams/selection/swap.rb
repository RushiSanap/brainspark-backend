module Exams
  module Selection
    # Puts another question into an existing exam question row, keeping position, part and lock.
    module Swap
      module_function

      def call(exam_question, question, source:, rule_key:)
        attrs = { question: question, question_version_id: question.current_version_id, source: source, rule_key: rule_key,
                  key_override: nil, dropped_mode: 'none' }
        attrs.merge!(Marking.question_defaults(exam_question.exam, exam_question.exam_part, question)) unless exam_question.marks_overridden
        exam_question.update!(attrs)
        exam_question
      end
    end
  end
end
