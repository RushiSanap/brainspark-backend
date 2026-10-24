# A class that has batches now lists the batch names it offers (PCM, PCB, PCMB ...), the same way it lists its batch
# types. Add batch picks one of them. Existing classes start with the names of the batches they already have.
class AddBatchNamesToCourses < ActiveRecord::Migration[8.1]
  def up
    add_column :courses, :batch_names, :string, array: true, default: [], null: false
    execute <<~SQL.squish
      UPDATE courses SET batch_names = COALESCE(
        (SELECT array_agg(DISTINCT b.name ORDER BY b.name) FROM batches b WHERE b.course_id = courses.id AND NOT b.default_batch),
        '{}')
    SQL
  end

  def down
    remove_column :courses, :batch_names
  end
end
