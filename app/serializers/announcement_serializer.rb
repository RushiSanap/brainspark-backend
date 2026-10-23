class AnnouncementSerializer < BaseSerializer
  def as_json(*)
    now = Time.current
    {
      id: object.id,
      title: object.title,
      body: object.body,
      audience: object.audience,
      author: { id: object.author_id, name: object.author&.name },
      published_at: time(object.published_at),
      expires_at: time(object.expires_at),
      status: status(now),
      created_at: time(object.created_at),
      updated_at: time(object.updated_at)
    }
  end

  private

  # scheduled (not yet visible) | current | expired
  def status(now)
    return 'scheduled' if object.published_at.nil? || object.published_at > now
    return 'expired' if object.expires_at && object.expires_at <= now

    'current'
  end
end
