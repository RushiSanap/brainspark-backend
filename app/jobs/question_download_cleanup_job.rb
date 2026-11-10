# Removes the files of downloads kept longer than QuestionDownload::KEEP_FOR; the rows stay, marked `expired`.
class QuestionDownloadCleanupJob < ApplicationJob
  queue_as :default

  def perform
    QuestionDownload.lapsed.find_each do |download|
      download.file.purge
      download.update!(status: 'expired')
    end
  end
end
