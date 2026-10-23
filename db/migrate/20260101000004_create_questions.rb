class CreateQuestions < ActiveRecord::Migration[8.1]
  def change
    create_table :questions do |t|
      t.references :subject, null: false, foreign_key: true
      t.references :section, null: false, foreign_key: true
      t.references :chapter, null: false, foreign_key: true
      t.references :topic, null: false, foreign_key: true
      t.string :nature, null: false, default: 'objective'      # objective | subjective
      t.string :answer_type, null: false, default: 'single'    # single | multiple | numerical | subjective
      t.string :difficulty, null: false, default: 'medium'     # easy | medium | hard
      t.string :status, null: false, default: 'draft'          # draft | ready | needs_review | archived
      t.string :source
      t.integer :year
      t.text :tags, array: true, null: false, default: []
      t.references :created_by, foreign_key: { to_table: :users }
      t.bigint :current_version_id
      t.string :ocr_status, null: false, default: 'pending'    # pending | done | failed | unavailable
      t.string :review_reason
      t.integer :usage_count, null: false, default: 0
      t.datetime :last_used_at
      t.integer :attempt_count, null: false, default: 0
      t.integer :correct_count, null: false, default: 0
      t.datetime :archived_at
      t.timestamps
    end
    add_index :questions, :status
    add_index :questions, :difficulty
    add_index :questions, :tags, using: :gin
    add_index :questions, %i[topic_id status]

    create_table :question_versions do |t|
      t.references :question, null: false, foreign_key: true
      t.integer :version_number, null: false
      t.string :display_mode, null: false, default: 'image'    # image | text | both
      t.string :option_mode, null: false, default: 'in_image'  # in_image | separate
      t.integer :option_count, null: false, default: 4
      t.text :question_text
      t.text :ocr_text
      t.text :correct_options, array: true, null: false, default: []
      t.decimal :numeric_answer, precision: 20, scale: 6
      t.decimal :numeric_min, precision: 20, scale: 6
      t.decimal :numeric_max, precision: 20, scale: 6
      t.text :solution_text
      t.text :model_answer
      t.references :created_by, foreign_key: { to_table: :users }
      t.string :change_note
      t.timestamps
    end
    add_index :question_versions, %i[question_id version_number], unique: true
    add_index :question_versions, :ocr_text, using: :gin, opclass: :gin_trgm_ops
    add_index :question_versions, :question_text, using: :gin, opclass: :gin_trgm_ops
    add_foreign_key :questions, :question_versions, column: :current_version_id

    create_table :question_options do |t|
      t.references :question_version, null: false, foreign_key: true
      t.string :label, null: false
      t.text :body_text
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :question_options, %i[question_version_id label], unique: true

    create_table :question_target_exams do |t|
      t.references :question, null: false, foreign_key: true
      t.references :target_exam, null: false, foreign_key: true
      t.timestamps
    end
    add_index :question_target_exams, %i[question_id target_exam_id], unique: true, name: 'index_qte_on_question_and_target_exam'

    create_table :question_grades do |t|
      t.references :question, null: false, foreign_key: true
      t.references :grade, null: false, foreign_key: true
      t.timestamps
    end
    add_index :question_grades, %i[question_id grade_id], unique: true
  end
end
