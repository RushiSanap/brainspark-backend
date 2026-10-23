class NotificationSerializer < BaseSerializer
  def as_json(*)
    {
      id: object.id,
      kind: object.kind,
      title: object.title,
      body: object.body,
      data: object.data,
      read: object.read?,
      read_at: time(object.read_at),
      created_at: time(object.created_at)
    }
  end
end
