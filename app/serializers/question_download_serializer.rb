# One row of the Downloads list. object: QuestionDownload (preload user, file_attachment)
class QuestionDownloadSerializer < BaseSerializer
  def as_json(*)
    d = object
    {
      id: d.id, kind: d.kind, status: d.status, filename: d.filename, question_count: d.question_count, summary: d.summary,
      include_answer_key: d.include_answer_key, error: d.error, created_at: time(d.created_at), expires_at: time(d.expires_at),
      created_by: { id: d.user_id, name: d.user.name, email: d.user.email }
    }
  end
end
