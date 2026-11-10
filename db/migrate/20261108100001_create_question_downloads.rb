# One row per question download (spreadsheet + images, or PDF): who asked, what was in it, and the generated file kept for 30 days.
class CreateQuestionDownloads < ActiveRecord::Migration[8.1]
  def change
    create_table :question_downloads do |t|
      t.references :user, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :status, null: false, default: 'preparing'
      t.string :filename
      t.integer :question_count, null: false, default: 0
      t.string :summary, null: false, default: ''
      t.jsonb :filters, null: false, default: {}
      t.boolean :include_answer_key, null: false, default: false
      t.text :error
      t.datetime :expires_at
      t.timestamps
    end
    add_index :question_downloads, %i[user_id created_at]
  end
end
