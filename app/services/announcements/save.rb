module Announcements
  # Creates or updates an announcement. When it becomes visible (published_at <= now) the audience's students get an
  # in-app notification (no email). A future published_at schedules the notification via AnnouncementPublishJob.
  class Save < BaseService
    Result = Struct.new(:announcement, :changeset, :notified, keyword_init: true)

    def initialize(author:, attrs:, announcement: nil)
      super()
      @author = author
      @attrs = attrs.to_h.stringify_keys
      @announcement = announcement
    end

    def call
      creating = @announcement.nil?
      @announcement ||= Announcement.new(author: @author)
      assign
      @announcement.save!
      changeset = @announcement.saved_changes.except('updated_at', 'created_at')
      notified = creating ? notify_or_schedule : 0
      Result.new(announcement: @announcement, changeset: changeset, notified: notified)
    end

    # Used by the job and on creation. Safe to call twice: never notifies the same announcement twice.
    def self.notify(announcement)
      return 0 if Notification.where(kind: 'announcement').exists?(['data @> ?', { announcement_id: announcement.id }.to_json])

      students = AudienceResolver.call(audience: announcement.audience)
      Notifications::Broadcast.call(users: students, kind: 'announcement', title: announcement.title,
                                    body: announcement.body.to_s.truncate(300), data: { announcement_id: announcement.id }, email: false)
    end

    private

    def assign # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      @announcement.title = @attrs['title'].to_s.strip if @attrs.key?('title')
      @announcement.body = @attrs['body'].to_s.strip if @attrs.key?('body')
      if @attrs.key?('audience') || @announcement.new_record?
        @announcement.audience = Audience.normalize(@attrs['audience'])
        authorize_audience!
      end
      @announcement.expires_at = parse_time('expires_at') if @attrs.key?('expires_at')
      @announcement.published_at = parse_time('published_at') || @announcement.published_at || Time.current if publish_given?
      validate_dates
    end

    # A teacher announces only to batches they teach (as with exam assignments): no all, location or grade audiences.
    # Admins are unrestricted. Refused with 403, like the exam assignment check.
    def authorize_audience!
      return unless @author.teacher?

      audience = @announcement.audience
      raise CanCan::AccessDenied unless audience.keys == ['batch_ids']
      raise CanCan::AccessDenied if (audience['batch_ids'] - @author.teaching_batch_ids).any?
    end

    def publish_given?
      @attrs.key?('published_at') || @announcement.new_record?
    end

    def parse_time(key)
      value = @attrs[key].presence
      return nil if value.nil?

      Time.zone.parse(value.to_s) || raise(ArgumentError)
    rescue ArgumentError
      raise UnprocessableError, "#{key.humanize} must be a valid date and time."
    end

    def validate_dates
      published = @announcement.published_at
      return unless published && @announcement.expires_at && @announcement.expires_at <= published

      raise UnprocessableError, 'The expiry must be after the publish time.'
    end

    def notify_or_schedule
      if @announcement.published_at <= Time.current
        self.class.notify(@announcement)
      else
        AnnouncementPublishJob.set(wait_until: @announcement.published_at).perform_later(@announcement.id)
        0
      end
    end
  end
end
