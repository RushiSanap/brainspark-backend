# One row of the bulk upload history. object: QuestionUpload (preload user, sheet_attachment/blob, images_zip_attachment/blob)
class QuestionUploadSerializer < BaseSerializer
  def as_json(*)
    upload = object
    {
      id: upload.id, token: upload.token, kind: upload.kind,
      sheet_filename: upload.sheet.attached? ? upload.sheet.filename.to_s : nil,
      images_zip_filename: upload.images_zip.attached? ? upload.images_zip.filename.to_s : nil,
      total_rows: upload.total_rows, created_count: upload.created_count, awaiting_count: upload.awaiting_count,
      uploaded_at: time(upload.created_at),
      uploaded_by: { id: upload.user_id, name: upload.user.name, email: upload.user.email }
    }
  end
end
