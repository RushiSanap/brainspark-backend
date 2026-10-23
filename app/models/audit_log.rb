# Append-only record of important actions. Rows are never updated or deleted.
class AuditLog < ApplicationRecord
  belongs_to :actor, class_name: 'User', optional: true

  before_update { raise ActiveRecord::ReadOnlyRecord, 'Audit logs cannot be changed' }
  before_destroy { raise ActiveRecord::ReadOnlyRecord, 'Audit logs cannot be deleted' }
  before_create { self.created_at ||= Time.current }

  def self.record!(actor:, action:, auditable: nil, changeset: {}, metadata: {}, request: nil)
    create!(actor: actor, action: action, auditable_type: auditable&.class&.name, auditable_id: auditable&.id,
            changeset: changeset, metadata: metadata, ip_address: request&.remote_ip,
            user_agent: request&.user_agent.to_s.first(255))
  end
end
