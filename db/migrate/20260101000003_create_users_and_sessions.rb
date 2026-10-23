class CreateUsersAndSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :role, null: false # admin | teacher | student
      t.string :username, null: false
      t.string :password_digest, null: false
      t.string :name, null: false
      t.string :email
      t.string :mobile
      t.boolean :active, null: false, default: true
      t.boolean :must_change_password, null: false, default: false
      t.integer :failed_login_attempts, null: false, default: 0
      t.datetime :locked_until
      t.datetime :last_login_at
      t.timestamps
    end
    add_index :users, 'lower(username)', unique: true, name: 'index_users_on_lower_username'
    add_index :users, :role

    create_table :student_profiles do |t|
      t.references :user, null: false, foreign_key: true, index: { unique: true }
      t.references :batch, foreign_key: true
      t.string :roll_number
      t.date :date_of_birth
      t.string :gender
      t.string :parent_name
      t.string :parent_mobile
      t.string :parent_email
      t.integer :extra_time_percent, null: false, default: 0
      t.text :notes
      t.timestamps
    end

    create_table :batch_enrollments do |t|
      t.references :student_profile, null: false, foreign_key: true
      t.references :batch, null: false, foreign_key: true
      t.date :started_on, null: false
      t.date :ended_on
      t.timestamps
    end

    create_table :teacher_subjects do |t|
      t.references :teacher, null: false, foreign_key: { to_table: :users }
      t.references :subject, null: false, foreign_key: true
      t.timestamps
    end
    add_index :teacher_subjects, %i[teacher_id subject_id], unique: true

    create_table :teacher_batches do |t|
      t.references :teacher, null: false, foreign_key: { to_table: :users }
      t.references :batch, null: false, foreign_key: true
      t.timestamps
    end
    add_index :teacher_batches, %i[teacher_id batch_id], unique: true

    create_table :auth_sessions do |t|
      t.references :user, null: false, foreign_key: true
      t.string :token_digest, null: false
      t.string :ip_address
      t.string :user_agent
      t.datetime :last_seen_at
      t.datetime :expires_at, null: false
      t.datetime :revoked_at
      t.string :revoked_reason
      t.timestamps
    end
    add_index :auth_sessions, :token_digest, unique: true
  end
end
