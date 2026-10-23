module Questions
  # Collects the problems that stop a question from being saved as "ready".
  module Readiness
    module_function

    # content: normalised content changes (Questions::Input#content); base: the current QuestionVersion (or nil)
    def errors(answer_type:, content:, target_exam_count:, base: nil, strict: true)
      pick = lambda { |key, default|
        if content.key?(key)
          content[key]
        else
          (base ? base.public_send(key) : default)
        end
      }
      key = Questions::Versioning.normalize_key(
        { option_mode: pick.call(:option_mode, 'in_image'), correct_options: pick.call(:correct_options, []),
          numeric_answer: pick.call(:numeric_answer, nil), numeric_min: pick.call(:numeric_min, nil),
          numeric_max: pick.call(:numeric_max, nil) }, answer_type
      )
      messages = Questions::AnswerKeyValidator.call(
        answer_type: answer_type, option_mode: key[:option_mode], option_count: pick.call(:option_count, 4) || 4,
        correct_options: key[:correct_options], numeric_answer: key[:numeric_answer], numeric_min: key[:numeric_min],
        numeric_max: key[:numeric_max], options: option_specs(content, base), strict: strict,
        has_content: content_present?(content, base, pick)
      )
      messages << 'Choose at least one target exam.' if strict && target_exam_count.zero?
      messages
    end

    def content_present?(content, base, pick)
      content[:question_image].present? || (base&.question_image&.attached? && true) || pick.call(:question_text, nil).present?
    end

    def option_specs(content, base) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      if content.key?(:options)
        content[:options].map do |o|
          previous = base&.options&.find { |b| b.label == o[:label] }
          kept_image = !o[:remove_image] && previous&.image&.attached?
          { label: o[:label], body_text: o[:body_text], has_image: o[:image].present? || kept_image || false }
        end
      else
        (base&.options || []).map { |o| { label: o.label, body_text: o.body_text, has_image: o.image.attached? } }
      end
    end
  end
end
