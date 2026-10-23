# Full content of one QuestionVersion for staff, including the answer key.
class QuestionVersionSerializer < BaseSerializer
  IMAGE_TTL = 30.minutes

  def as_json(*) # rubocop:disable Metrics/AbcSize
    v = object
    {
      id: v.id,
      version_number: v.version_number,
      display_mode: v.display_mode,
      option_mode: v.option_mode,
      option_count: v.option_count,
      question_text: v.question_text,
      ocr_text: v.ocr_text,
      ocr_suggestion: Questions::RunOcr.suggestion(v),
      question_image_url: url(v.question_image),
      original_image_url: url(v.original_image),
      reference_images: v.reference_images.map { |a| { id: a.id, url: url(a) } },
      options: v.options.map { |o| { label: o.label, body_text: o.body_text, image_url: url(o.image) } },
      answer_key: self.class.answer_key(v),
      solution_text: v.solution_text,
      solution_image_url: url(v.solution_image),
      model_answer: v.model_answer,
      change_note: v.change_note,
      created_by: v.created_by && { id: v.created_by.id, name: v.created_by.name },
      created_at: time(v.created_at)
    }
  end

  def self.answer_key(version)
    { correct_options: version.correct_options.sort, numeric_answer: version.numeric_answer&.to_f,
      numeric_min: version.numeric_min&.to_f, numeric_max: version.numeric_max&.to_f }
  end

  private

  def url(attachment)
    FileUrl.for(attachment, expires_in: IMAGE_TTL)
  end
end
