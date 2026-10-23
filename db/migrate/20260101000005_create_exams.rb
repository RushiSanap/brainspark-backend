class CreateExams < ActiveRecord::Migration[8.1]
  def change
    create_table :exams do |t|
      t.string :title, null: false
      t.text :description
      t.text :instructions
      t.string :category, null: false, default: 'custom' # full_mock | subject_test | chapter_test | topic_test | custom
      t.references :target_exam, foreign_key: true
      t.references :creator, null: false, foreign_key: { to_table: :users }
      t.string :status, null: false, default: 'draft'     # draft | published | cancelled
      t.boolean :is_demo, null: false, default: false
      t.string :selection_mode, null: false, default: 'manual' # manual | random | hybrid

      # pattern & marking
      t.integer :total_questions, null: false, default: 0
      t.decimal :total_marks, precision: 10, scale: 2, null: false, default: 0
      t.decimal :marks_per_question, precision: 8, scale: 2, null: false, default: 1
      t.boolean :negative_marking, null: false, default: false
      t.decimal :negative_marks, precision: 8, scale: 2, null: false, default: 0
      t.string :multiple_scheme, null: false, default: 'all_or_nothing' # all_or_nothing | partial
      t.boolean :numerical_negative, null: false, default: false
      t.integer :duration_minutes, null: false, default: 60

      # schedule
      t.datetime :window_start_at
      t.datetime :window_end_at
      t.datetime :hard_login_at
      t.datetime :hard_end_at

      # behaviour
      t.string :navigation, null: false, default: 'free'        # free | sequential
      t.boolean :allow_back, null: false, default: true
      t.boolean :shuffle_questions, null: false, default: false
      t.boolean :shuffle_options, null: false, default: false
      t.string :early_submit, null: false, default: 'allowed'   # allowed | not_allowed | after_minutes
      t.integer :early_submit_after_minutes
      t.boolean :part_wise_timing, null: false, default: false
      t.string :part_switching, null: false, default: 'free'    # free | fixed
      t.string :timer_mode, null: false, default: 'continuous'  # continuous | pause
      t.integer :heartbeat_timeout_seconds, null: false, default: 30
      t.integer :max_pauses
      t.integer :max_paused_seconds
      t.boolean :count_marked_answered, null: false, default: true
      t.string :calculator, null: false, default: 'none'        # none | basic | scientific
      t.boolean :scratchpad, null: false, default: true

      # results
      t.string :result_publish_mode, null: false, default: 'scheduled' # immediate | scheduled | manual
      t.datetime :result_publish_at
      t.datetime :results_published_at
      t.string :result_visibility, null: false, default: 'own_rank'    # own | own_rank | full_list
      t.boolean :show_solutions, null: false, default: true
      t.boolean :show_answers, null: false, default: true
      t.boolean :allow_objections, null: false, default: false
      t.datetime :objection_deadline_at

      # integrity
      t.boolean :fullscreen_required, null: false, default: true
      t.integer :tab_switch_limit
      t.boolean :auto_submit_on_violations, null: false, default: false
      t.boolean :watermark, null: false, default: true

      t.datetime :published_at
      t.datetime :cancelled_at
      t.timestamps
    end
    add_index :exams, :status
    add_index :exams, :window_start_at

    create_table :exam_parts do |t|
      t.references :exam, null: false, foreign_key: true
      t.references :subject, foreign_key: true
      t.string :name, null: false
      t.integer :position, null: false, default: 0
      t.integer :question_count, null: false, default: 0
      t.integer :duration_minutes
      t.timestamps
    end

    create_table :exam_questions do |t|
      t.references :exam, null: false, foreign_key: true
      t.references :exam_part, null: false, foreign_key: true
      t.references :question, null: false, foreign_key: true
      t.references :question_version, null: false, foreign_key: true
      t.integer :position, null: false, default: 0
      t.decimal :marks, precision: 8, scale: 2, null: false, default: 1
      t.decimal :negative_marks, precision: 8, scale: 2, null: false, default: 0
      t.boolean :locked, null: false, default: false
      t.string :source, null: false, default: 'manual' # manual | random
      t.string :rule_key
      t.jsonb :key_override                            # {correct_options:[], numeric_answer:, numeric_min:, numeric_max:}
      t.string :dropped_mode, null: false, default: 'none' # none | full_marks | excluded
      t.timestamps
    end
    add_index :exam_questions, %i[exam_id question_id], unique: true
    add_index :exam_questions, %i[exam_id position]

    create_table :selection_rules do |t|
      t.references :exam, null: false, foreign_key: true
      t.references :exam_part, foreign_key: true
      t.integer :position, null: false, default: 0
      t.jsonb :config, null: false, default: {}
      t.timestamps
    end

    create_table :exam_assignments do |t|
      t.references :exam, null: false, foreign_key: true
      t.string :assignable_type, null: false # Grade | Batch | User
      t.bigint :assignable_id, null: false
      t.references :location, foreign_key: true
      t.timestamps
    end
    add_index :exam_assignments, %i[exam_id assignable_type assignable_id], unique: true, name: 'index_exam_assignments_unique_target'

    create_table :exam_students do |t|
      t.references :exam, null: false, foreign_key: true
      t.references :student, null: false, foreign_key: { to_table: :users }
      t.integer :compensatory_minutes, null: false, default: 0
      t.boolean :allow_past_hard_end, null: false, default: false
      t.datetime :window_start_override_at
      t.datetime :hard_login_override_at
      t.datetime :hard_end_override_at
      t.string :source, null: false, default: 'assignment'
      t.timestamps
    end
    add_index :exam_students, %i[exam_id student_id], unique: true

    create_table :exam_templates do |t|
      t.string :name, null: false
      t.references :creator, foreign_key: { to_table: :users }
      t.jsonb :config, null: false, default: {}
      t.timestamps
    end
  end
end
