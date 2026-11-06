# One row per bulk upload (template or screenshots): who, when, how many, the files kept for download, and the questions created.
# `token` is the value of the hidden "batch:<token>" tag the upload puts on its questions.
class CreateQuestionUploads < ActiveRecord::Migration[8.1]
  class MigrationQuestion < ActiveRecord::Base
    self.table_name = 'questions'
  end

  class MigrationUpload < ActiveRecord::Base
    self.table_name = 'question_uploads'
  end

  def up
    create_table :question_uploads do |t|
      t.references :user, null: false, foreign_key: true
      t.string :token, null: false
      t.string :kind, null: false, default: 'template'
      t.integer :total_rows, null: false, default: 0
      t.integer :created_count, null: false, default: 0
      t.jsonb :result, null: false, default: []
      t.timestamps
    end
    add_index :question_uploads, :token, unique: true
    add_index :question_uploads, %i[user_id created_at]
    backfill
  end

  def down
    drop_table :question_uploads
  end

  private

  # Every earlier screenshot upload becomes a record, so its drafts can still be opened from the review page.
  def backfill # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
    MigrationUpload.reset_column_information
    groups = Hash.new { |h, k| h[k] = [] }
    MigrationQuestion.where("array_to_string(tags, ',') LIKE '%batch:%'").find_each do |question|
      token = question.tags.find { |t| t.start_with?('batch:') }&.delete_prefix('batch:')
      groups[token] << question if token && question.created_by_id
    end
    groups.each do |token, questions|
      first = questions.min_by(&:id)
      MigrationUpload.create!(user_id: first.created_by_id, token: token, kind: 'screenshots', total_rows: questions.size,
                              created_count: questions.size, created_at: first.created_at, updated_at: first.created_at,
                              result: questions.sort_by(&:id).each_with_index.map { |q, i| { sequence: i + 1, id: q.id, code: q.code } })
    end
  end
end
