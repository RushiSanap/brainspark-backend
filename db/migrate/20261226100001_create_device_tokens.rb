# Push tokens (FCM for Android, the browser push subscription for the web) so the server can alert a student's devices.
class CreateDeviceTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :device_tokens do |t|
      t.references :user, null: false, foreign_key: true
      t.string :token, null: false
      t.string :platform, null: false
      t.datetime :last_seen_at
      t.timestamps
    end
    add_index :device_tokens, :token, unique: true
  end
end
