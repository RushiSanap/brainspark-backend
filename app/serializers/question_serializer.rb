# One row of the question bank (list view, grid thumbnails, tagging queue).
# options: editable_subject_ids: nil (may edit everything) or [ids]
class QuestionSerializer < BaseSerializer
  THUMB_TTL = 30.minutes

  def as_json(*) # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
    version = object.current_version
    {
      id: object.id,
      code: object.code,
      status: object.status,
      review_reason: object.review_reason,
      tags: visible_tags,
      upload_batch: batch_token,
      difficulty: object.difficulty,
      nature: object.nature,
      answer_type: object.answer_type,
      source: object.source,
      year: object.year,
      subject: ref(object.subject),
      section: ref(object.section),
      chapter: ref(object.chapter),
      topic: ref(object.topic),
      target_exams: object.target_exams.map { |t| { id: t.id, name: t.name } },
      grade_ids: object.question_grades.map(&:grade_id).sort,
      usage_count: object.usage_count,
      last_used_at: time(object.last_used_at),
      attempt_count: object.attempt_count,
      accuracy: object.accuracy&.to_f,
      question_image_url: version && FileUrl.for(version.question_image, expires_in: THUMB_TTL),
      question_text: version&.question_text,
      version_number: version&.version_number,
      ocr_status: object.ocr_status,
      created_by: object.created_by && { id: object.created_by.id, name: object.created_by.name },
      created_at: time(object.created_at),
      updated_at: time(object.updated_at),
      can_edit: editable?
    }
  end

  private

  def ref(record)
    { id: record.id, name: record.name }
  end

  def visible_tags
    object.tags.grep_v(/\A#{Questions::Input::BATCH_PREFIX}/o)
  end

  def batch_token
    object.tags.find { |t| t.start_with?(Questions::Input::BATCH_PREFIX) }&.delete_prefix(Questions::Input::BATCH_PREFIX)
  end

  def editable?
    ids = options[:editable_subject_ids]
    ids.nil? || ids.include?(object.subject_id)
  end
end
