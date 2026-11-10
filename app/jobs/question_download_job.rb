# Makes the file of a QuestionDownload in the background and attaches it, or records why it failed.
class QuestionDownloadJob < ApplicationJob
  queue_as :default

  INCLUDES = [:subject, :target_exams, { section: :grade }, :chapter, :topic,
              { current_version: [{ question_image_attachment: :blob }, { options: { image_attachment: :blob } }] }].freeze

  def perform(download_id)
    download = QuestionDownload.find_by(id: download_id)
    return unless download

    download.update!(status: 'preparing', error: nil)
    search = Questions::Search.new(download.search_params, user: download.user)
    questions = search.sorted.limit(QuestionDownload::MAX_QUESTIONS).includes(*INCLUDES).to_a
    built = build(download, questions)
    download.file.attach(io: built.io, filename: built.filename, content_type: built.content_type)
    download.update!(status: 'ready', filename: built.filename, question_count: questions.size, expires_at: QuestionDownload::KEEP_FOR.from_now)
  rescue StandardError => e
    Rails.logger.error("[QuestionDownloadJob] #{e.class}: #{e.message}")
    download&.update(status: 'failed', error: e.message.to_s.first(500))
  end

  private

  def build(download, questions)
    if download.kind_template?
      Questions::TemplateExport.call(questions: questions, summary: download.summary)
    else
      Pdf::QuestionBank.call(questions: questions, summary: download.summary, user: download.user,
                             include_answer_key: download.include_answer_key)
    end
  end
end
