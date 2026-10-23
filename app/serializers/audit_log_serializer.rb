class AuditLogSerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/AbcSize
    {
      id: object.id,
      action: object.action,
      actor: object.actor && { id: object.actor.id, name: object.actor.name, username: object.actor.username, role: object.actor.role },
      actor_name: object.actor&.name,
      auditable_type: object.auditable_type,
      auditable_id: object.auditable_id,
      changeset: object.changeset,
      metadata: object.metadata,
      ip_address: object.ip_address,
      user_agent: object.user_agent,
      created_at: time(object.created_at)
    }
  end
end
