class CreateCommunicationAndAudit < ActiveRecord::Migration[8.1]
  def change
    create_table :notifications do |t|
      t.references :user, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :title, null: false
      t.text :body
      t.jsonb :data, null: false, default: {}
      t.datetime :read_at
      t.datetime :emailed_at
      t.timestamps
    end
    add_index :notifications, %i[user_id read_at]

    create_table :announcements do |t|
      t.references :author, null: false, foreign_key: { to_table: :users }
      t.string :title, null: false
      t.text :body, null: false
      t.jsonb :audience, null: false, default: {} # {all:true} or {location_ids:[],grade_ids:[],batch_ids:[]}
      t.datetime :published_at
      t.datetime :expires_at
      t.timestamps
    end

    create_table :audit_logs do |t|
      t.references :actor, foreign_key: { to_table: :users }
      t.string :action, null: false
      t.string :auditable_type
      t.bigint :auditable_id
      t.jsonb :changeset, null: false, default: {}
      t.jsonb :metadata, null: false, default: {}
      t.string :ip_address
      t.string :user_agent
      t.datetime :created_at, null: false
    end
    add_index :audit_logs, %i[auditable_type auditable_id]
    add_index :audit_logs, :action
    add_index :audit_logs, :created_at
  end
end
