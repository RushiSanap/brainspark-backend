# Full question for the edit / review screen: the list row plus current version, version history, exam usage and stats.
class QuestionDetailSerializer < QuestionSerializer
  def as_json(*)
    super.merge(
      version: object.current_version && QuestionVersionSerializer.new(object.current_version).as_json,
      versions: object.versions.map { |v| version_summary(v) },
      exams: exam_usage,
      stats: { usage_count: object.usage_count, last_used_at: time(object.last_used_at), attempt_count: object.attempt_count,
               correct_count: object.correct_count, accuracy: object.accuracy&.to_f }
    )
  end

  private

  def version_summary(version)
    { id: version.id, version_number: version.version_number, change_note: version.change_note,
      created_by: version.created_by && { id: version.created_by.id, name: version.created_by.name },
      created_at: time(version.created_at), current: version.id == object.current_version_id }
  end

  def exam_usage
    object.exam_questions.includes(:exam).order(:id).map do |eq|
      exam = eq.exam
      { exam_id: exam.id, title: exam.title, status: exam.status, date: time(exam.window_start_at),
        question_version_id: eq.question_version_id }
    end
  end
end
