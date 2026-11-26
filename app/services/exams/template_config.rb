module Exams
  # Converts between an exam and a template `config` (the reusable pattern: marking, duration, settings and parts).
  module TemplateConfig
    PATTERN_KEYS = %w[category total_questions total_marks marks_per_question negative_marking negative_marks multiple_scheme
                      numerical_negative duration_minutes selection_mode instructions].freeze
    SETTING_KEYS = (Attributes::BEHAVIOUR + %i[result_publish_mode result_visibility show_solutions show_answers allow_objections])
                   .map(&:to_s).freeze

    module_function

    def from_exam(exam)
      config = exam.attributes.slice(*PATTERN_KEYS).transform_values { |v| v.is_a?(BigDecimal) ? v.to_f : v }
      config['target_exam_name'] = exam.target_exam&.name
      config['settings'] = exam.attributes.slice(*SETTING_KEYS)
      config['parts'] = exam.parts.map { |p| part_config(p) }
      config
    end

    def part_config(part)
      { 'name' => part.name, 'subject_id' => part.subject_id, 'subject_name' => part.subject&.name, 'question_count' => part.question_count,
        'duration_minutes' => part.duration_minutes, 'shares_timer' => part.shares_timer,
        'marks_per_question' => part.marks_per_question&.to_f, 'negative_marks' => part.negative_marks&.to_f }
    end

    # Exam attributes carried by a template.
    def exam_attributes(config)
      config = (config || {}).stringify_keys
      attrs = config.slice(*PATTERN_KEYS).symbolize_keys
      attrs.merge!((config['settings'] || {}).slice(*SETTING_KEYS).symbolize_keys)
      # older templates stored a code, which was the name for the seeded exams
      name = config['target_exam_name'] || config['target_exam_code']
      target = name && TargetExam.where('lower(name) = ?', name.to_s.downcase).first
      attrs[:target_exam_id] = target.id if target
      attrs
    end

    # Part attributes, linking subjects by id (saved templates) or by name (built-in templates).
    def part_attributes(config)
      Array((config || {}).stringify_keys['parts']).each_with_index.map do |p, i|
        p = p.stringify_keys
        subject_id = p['subject_id'] && Subject.unscoped.exists?(p['subject_id']) ? p['subject_id'] : subject_by_name(p['subject_name'])&.id
        { name: p['name'], subject_id: subject_id, question_count: p['question_count'].to_i, duration_minutes: p['duration_minutes'],
          shares_timer: i.positive? && p['shares_timer'] == true, marks_per_question: p['marks_per_question'],
          negative_marks: p['negative_marks'], position: i }
      end
    end

    def subject_by_name(name)
      return nil if name.blank?

      Subject.unscoped.where('lower(name) = ?', name.to_s.downcase).first
    end
  end
end
