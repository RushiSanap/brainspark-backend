# Extracts text from a question image in the background. Args: question id, version id.
class QuestionOcrJob < ApplicationJob
  queue_as :default

  def perform(question_id, version_id = nil)
    question = Question.find_by(id: question_id)
    return unless question

    version = QuestionVersion.find_by(id: version_id || question.current_version_id)
    return unless version

    Questions::RunOcr.call(version: version)
  end
end
