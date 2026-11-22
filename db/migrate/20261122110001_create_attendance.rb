# Attendance: one register per batch, date and session (morning or afternoon), with a status per student;
# and one mark per teacher per day, kept by admins.
class CreateAttendance < ActiveRecord::Migration[8.1]
  def change
    create_table :attendance_sessions do |t|
      t.references :batch, null: false, foreign_key: true
      t.date :date, null: false
      t.string :period, null: false, default: 'morning'
      t.references :taken_by, null: false, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :attendance_sessions, %i[batch_id date period], unique: true

    create_table :attendance_records do |t|
      t.references :attendance_session, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :status, null: false
      t.timestamps
    end
    add_index :attendance_records, %i[attendance_session_id user_id], unique: true

    create_table :teacher_attendance_records do |t|
      t.references :user, null: false, foreign_key: true
      t.date :date, null: false
      t.string :status, null: false
      t.references :marked_by, null: false, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :teacher_attendance_records, %i[user_id date], unique: true
  end
end
