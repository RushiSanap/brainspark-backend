# How a question is shown to a student (and in "Preview as student" for staff).
# object: QuestionVersion
# options: exam_question: ExamQuestion (optional), number: Integer, option_order: [labels] (only used when option_mode is 'separate'),
#          include_key: false, include_solution: false
class StudentQuestionSerializer < BaseSerializer
  IMAGE_TTL = 30.minutes

  def as_json(*)
    version = object
    question = version.question
    exam_question = options[:exam_question]

    data = {
      question_id: question.id,
      question_version_id: version.id,
      exam_question_id: exam_question&.id,
      part_id: exam_question&.exam_part_id,
      number: options[:number],
      answer_type: question.answer_type,
      difficulty: question.difficulty,
      marks: exam_question&.marks&.to_f,
      negative_marks: exam_question&.negative_marks&.to_f,
      display_mode: version.display_mode,
      question_text: version.display_mode == 'image' ? nil : version.question_text,
      question_image_url: version.display_mode == 'text' ? nil : FileUrl.for(version.question_image, expires_in: IMAGE_TTL),
      reference_image_urls: version.reference_images.map { |img| FileUrl.for(img, expires_in: IMAGE_TTL) },
      option_mode: version.option_mode,
      option_count: version.option_count,
      options: options_payload(version)
    }

    if options[:include_key]
      key = (exam_question&.effective_key || version.answer_key)
      data.merge!(correct_options: key[:correct_options], numeric_answer: key[:numeric_answer]&.to_f,
                  numeric_min: key[:numeric_min]&.to_f, numeric_max: key[:numeric_max]&.to_f)
    end

    if options[:include_solution]
      data.merge!(solution_text: version.solution_text, solution_image_url: FileUrl.for(version.solution_image, expires_in: IMAGE_TTL))
    end

    data
  end

  private

  # Options shown as plain A/B/C/D buttons when they live inside the screenshot,
  # or as text/image choices when entered separately. `label` is the key label used when saving answers;
  # `display_label` is the letter shown on screen (differs from `label` when options are shuffled).
  def options_payload(version)
    return [] if object.question.answer_type_numerical? || object.question.answer_type_subjective?

    if version.option_mode == 'in_image'
      return version.option_labels.map { |l| { label: l, display_label: l } }
    end

    by_label = version.options.index_by(&:label)
    order = options[:option_order].presence || version.option_labels
    order.each_with_index.map do |label, idx|
      opt = by_label[label]
      { label: label, display_label: ('A'..'F').to_a[idx], text: opt&.body_text, image_url: FileUrl.for(opt&.image, expires_in: IMAGE_TTL) }
    end
  end
end
