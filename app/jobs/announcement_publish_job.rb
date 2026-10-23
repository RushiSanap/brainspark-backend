# Sends the in-app notifications for an announcement that was scheduled for later.
class AnnouncementPublishJob < ApplicationJob
  queue_as :default

  def perform(announcement_id)
    announcement = Announcement.find_by(id: announcement_id)
    return if announcement.nil? || announcement.published_at > Time.current

    Announcements::Save.notify(announcement)
  end
end
