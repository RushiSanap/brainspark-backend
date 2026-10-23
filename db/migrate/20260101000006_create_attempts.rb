class CreateAttempts < ActiveRecord::Migration[8.1]
  def change
    create_table :attempts do |t|
      t.references :exam, null: false, foreign_key: true
      t.references :student, null: false, foreign_key: { to_table: :users }
      t.integer :attempt_number, null: false, default: 1
      t.string :status, null: false, default: 'in_progress' # in_progress | paused | submitted | auto_submitted
      t.datetime :started_at, null: false
      t.datetime :effective_end_at, null: false
      t.integer :base_duration_seconds, null: false
      t.integer :extra_seconds, null: false, default: 0
      t.datetime :paused_at
      t.integer :total_paused_seconds, null: false, default: 0
      t.integer :pause_count, null: false, default: 0
      t.datetime :last_heartbeat_at
      t.datetime :submitted_at
      t.string :submit_reason # student | timeout | hard_end | forced | violations
      t.bigint :question_order, array: true, null: false, default: []
      t.jsonb :option_orders, null: false, default: {}
      t.jsonb :part_state, null: false, default: {} # {part_id => {started_at:, ends_at:, submitted:}}
      t.bigint :current_exam_question_id
      t.string :ip_address
      t.string :user_agent
      t.integer :violation_count, null: false, default: 0
      t.references :auth_session, foreign_key: true
      t.timestamps
    end
    add_index :attempts, %i[exam_id student_id attempt_number], unique: true
    add_index :attempts, %i[status effective_end_at]

    create_table :responses do |t|
      t.references :attempt, null: false, foreign_key: true
      t.references :exam_question, null: false, foreign_key: true
      t.text :selected_options, array: true, null: false, default: []
      t.decimal :numeric_value, precision: 20, scale: 6
      t.string :status, null: false, default: 'not_visited' # not_visited | not_answered | answered | marked | answered_marked
      t.integer :time_spent_seconds, null: false, default: 0
      t.bigint :client_seq, null: false, default: 0
      t.datetime :visited_at
      t.datetime :answered_at
      t.string :outcome # correct | wrong | partial | unattempted | dropped
      t.decimal :marks_awarded, precision: 8, scale: 2
      t.timestamps
    end
    add_index :responses, %i[attempt_id exam_question_id], unique: true

    create_table :attempt_events do |t|
      t.references :attempt, null: false, foreign_key: true
      t.string :kind, null: false
      t.jsonb :data, null: false, default: {}
      t.string :ip_address
      t.string :user_agent
      t.datetime :created_at, null: false
    end
    add_index :attempt_events, %i[attempt_id kind]

    create_table :results do |t|
      t.references :attempt, null: false, foreign_key: true, index: { unique: true }
      t.references :exam, null: false, foreign_key: true
      t.references :student, null: false, foreign_key: { to_table: :users }
      t.references :batch, foreign_key: true
      t.references :location, foreign_key: true
      t.decimal :score, precision: 10, scale: 2, null: false, default: 0
      t.decimal :max_score, precision: 10, scale: 2, null: false, default: 0
      t.integer :correct_count, null: false, default: 0
      t.integer :wrong_count, null: false, default: 0
      t.integer :partial_count, null: false, default: 0
      t.integer :unattempted_count, null: false, default: 0
      t.decimal :accuracy, precision: 6, scale: 2
      t.integer :time_taken_seconds
      t.integer :rank_overall
      t.integer :rank_location
      t.integer :rank_batch
      t.decimal :percentile, precision: 6, scale: 2
      t.jsonb :breakdown, null: false, default: {} # {parts:[], sections:[], chapters:[], topics:[]}
      t.datetime :evaluated_at
      t.integer :evaluation_version, null: false, default: 1
      t.timestamps
    end
    add_index :results, %i[exam_id score]

    create_table :objections do |t|
      t.references :exam_question, null: false, foreign_key: true
      t.references :student, null: false, foreign_key: { to_table: :users }
      t.text :reason, null: false
      t.string :status, null: false, default: 'pending' # pending | rejected | key_changed | multiple_accepted | dropped
      t.text :resolution_note
      t.references :resolved_by, foreign_key: { to_table: :users }
      t.datetime :resolved_at
      t.timestamps
    end
    add_index :objections, %i[exam_question_id student_id], unique: true

    create_table :bookmarks do |t|
      t.references :student, null: false, foreign_key: { to_table: :users }
      t.references :question, null: false, foreign_key: true
      t.references :exam, foreign_key: true
      t.text :note
      t.timestamps
    end
    add_index :bookmarks, %i[student_id question_id], unique: true
  end
end
