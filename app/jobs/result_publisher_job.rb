# Runs every minute (config/schedule.yml): publishes results of `scheduled` exams whose publish time has passed and of
# `immediate` exams that already have a result (safety net; EvaluateAttemptJob normally does this right away).
class ResultPublisherJob < ApplicationJob
  queue_as :default

  def perform(now = Time.current)
    now = Time.zone.parse(now) if now.is_a?(String)
    published = 0
    due(now).find_each do |exam|
      Results::Publish.call(exam: exam, notify: true, only_new: true, now: now)
      published += 1
    rescue StandardError => e
      Rails.logger.error("ResultPublisher failed for exam #{exam.id}: #{e.class}: #{e.message}")
    end
    published
  end

  private

  def due(now)
    unpublished = Exam.where(status: 'published', is_demo: false, results_published_at: nil)
    scheduled = unpublished.where(result_publish_mode: 'scheduled').where(result_publish_at: ..now)
    immediate = unpublished.where(result_publish_mode: 'immediate').where(id: Result.select(:exam_id))
    scheduled.or(immediate)
  end
end
