# A class at a location (the `courses` table) now decides its own shape: whether it has batches, whether those
# batches are split into types (Regular / Integrated / ...), and which subjects each batch teaches.
class RestructureClassesAndBatches < ActiveRecord::Migration[8.1]
  def up
    change_table :courses, bulk: true do |t|
      t.boolean :has_batches, default: true, null: false
      t.boolean :has_batch_types, default: false, null: false
      t.string :batch_types, array: true, default: [], null: false
    end
    add_column :batches, :default_batch, :boolean, default: false, null: false

    create_table :batch_subjects do |t|
      t.references :batch, null: false, foreign_key: true
      t.references :subject, null: false, foreign_key: true
      t.timestamps
    end
    add_index :batch_subjects, %i[batch_id subject_id], unique: true

    # the old rule (one name per course and year) would block merging courses, and the new one allows the same name
    # under different types, so it goes first
    remove_index :batches, name: 'index_batches_on_course_id_and_name_and_academic_year'
    merge_duplicate_classes
    backfill_types_and_subjects

    add_index :batches, %i[course_id batch_type name academic_year], unique: true, name: 'index_batches_uniqueness'
    add_index :batches, :course_id, unique: true, where: 'default_batch', name: 'index_batches_one_default_per_class'
    add_index :courses, %i[location_id grade_id], unique: true, name: 'index_courses_one_per_location_and_grade'
  end

  def down
    remove_index :courses, name: 'index_courses_one_per_location_and_grade'
    remove_index :batches, name: 'index_batches_one_default_per_class'
    remove_index :batches, name: 'index_batches_uniqueness'
    # fails if two batches of different types now share a name: rename them first
    add_index :batches, %i[course_id name academic_year], unique: true, name: 'index_batches_on_course_id_and_name_and_academic_year'
    drop_table :batch_subjects
    remove_column :batches, :default_batch
    remove_columns :courses, :batch_types, :has_batch_types, :has_batches
  end

  private

  # Older data allowed several courses (JEE, NEET...) for one location and class. They become one class: the oldest
  # course is kept and the others' batches and subjects move onto it.
  def merge_duplicate_classes
    # a batch that would end up with the same type, name and year as another one gets its old course's name appended
    execute <<~SQL.squish
      UPDATE batches b SET name = b.name || ' (' || c.name || ')'
      FROM courses c JOIN (
        SELECT location_id, grade_id, MIN(id) AS keep_id FROM courses GROUP BY location_id, grade_id HAVING COUNT(*) > 1
      ) keep ON keep.location_id = c.location_id AND keep.grade_id = c.grade_id
      WHERE b.course_id = c.id AND c.id <> keep.keep_id AND EXISTS (
        SELECT 1 FROM batches o JOIN courses oc ON oc.id = o.course_id
        WHERE oc.location_id = c.location_id AND oc.grade_id = c.grade_id AND o.id <> b.id
          AND o.batch_type = b.batch_type AND o.name = b.name AND o.academic_year = b.academic_year
      )
    SQL
    execute <<~SQL.squish
      UPDATE batches SET course_id = keep.keep_id
      FROM courses c JOIN (
        SELECT location_id, grade_id, MIN(id) AS keep_id FROM courses GROUP BY location_id, grade_id HAVING COUNT(*) > 1
      ) keep ON keep.location_id = c.location_id AND keep.grade_id = c.grade_id
      WHERE batches.course_id = c.id AND c.id <> keep.keep_id
    SQL
    execute <<~SQL.squish
      INSERT INTO course_subjects (course_id, subject_id, created_at, updated_at)
      SELECT keep.keep_id, cs.subject_id, NOW(), NOW()
      FROM course_subjects cs JOIN courses c ON c.id = cs.course_id
      JOIN (SELECT location_id, grade_id, MIN(id) AS keep_id FROM courses GROUP BY location_id, grade_id HAVING COUNT(*) > 1) keep
        ON keep.location_id = c.location_id AND keep.grade_id = c.grade_id
      WHERE c.id <> keep.keep_id
      ON CONFLICT DO NOTHING
    SQL
    execute <<~SQL.squish
      DELETE FROM course_subjects cs USING courses c JOIN (SELECT location_id, grade_id, MIN(id) AS keep_id FROM courses GROUP BY location_id, grade_id HAVING COUNT(*) > 1) keep
        ON keep.location_id = c.location_id AND keep.grade_id = c.grade_id
      WHERE cs.course_id = c.id AND c.id <> keep.keep_id
    SQL
    execute <<~SQL.squish
      DELETE FROM courses c USING (SELECT location_id, grade_id, MIN(id) AS keep_id FROM courses GROUP BY location_id, grade_id HAVING COUNT(*) > 1) keep
      WHERE c.location_id = keep.location_id AND c.grade_id = keep.grade_id AND c.id <> keep.keep_id
    SQL
  end

  # Classes whose batches already use Regular/Integrated switch the "types" setting on; every batch starts with the
  # subjects its class had.
  def backfill_types_and_subjects
    execute <<~SQL.squish
      UPDATE courses SET has_batch_types = TRUE, batch_types = typed.types
      FROM (SELECT course_id, ARRAY_AGG(batch_type ORDER BY rank) AS types
            FROM (SELECT DISTINCT course_id, batch_type,
                         CASE batch_type WHEN 'regular' THEN 1 WHEN 'integrated' THEN 2 WHEN 'standard' THEN 4 ELSE 3 END AS rank FROM batches) kinds
            GROUP BY course_id HAVING COUNT(*) FILTER (WHERE batch_type <> 'standard') > 0) typed
      WHERE courses.id = typed.course_id
    SQL
    execute <<~SQL.squish
      INSERT INTO batch_subjects (batch_id, subject_id, created_at, updated_at)
      SELECT b.id, cs.subject_id, NOW(), NOW() FROM batches b JOIN course_subjects cs ON cs.course_id = b.course_id
    SQL
  end
end
