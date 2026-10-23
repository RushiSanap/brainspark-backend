# Subjects are taught in classes, and sections (with their chapters and topics) are set up per class.
# Existing data: every subject is linked to Class 11 and Class 12; all existing sections go under Class 11 (so no
# question is re-tagged) and Class 12 starts with an empty default "General" section per subject.
class LinkSubjectsToClasses < ActiveRecord::Migration[8.1]
  def up
    create_table :subject_grades do |t|
      t.references :subject, null: false, foreign_key: true
      t.references :grade, null: false, foreign_key: true
      t.timestamps
    end
    add_index :subject_grades, %i[subject_id grade_id], unique: true

    add_reference :sections, :grade, foreign_key: true, index: true
    remove_index :sections, name: 'index_sections_on_subject_id_and_name'

    backfill
    change_column_null :sections, :grade_id, false
    add_index :sections, %i[subject_id grade_id name], unique: true, name: 'index_sections_on_subject_grade_and_name'

    drop_table :chapter_grades
    remove_index :target_exams, name: 'index_target_exams_on_code'
    remove_columns :target_exams, :code
    remove_columns :subjects, :code
  end

  def down
    add_column :subjects, :code, :string
    add_column :target_exams, :code, :string
    execute "UPDATE target_exams SET code = UPPER(LEFT(REGEXP_REPLACE(name, '[^A-Za-z0-9]', '', 'g'), 12)) || id"
    change_column_null :target_exams, :code, false
    add_index :target_exams, :code, unique: true, name: 'index_target_exams_on_code'

    create_table :chapter_grades do |t|
      t.references :chapter, null: false, foreign_key: true
      t.references :grade, null: false, foreign_key: true
      t.timestamps
    end
    add_index :chapter_grades, %i[chapter_id grade_id], unique: true

    remove_index :sections, name: 'index_sections_on_subject_grade_and_name'
    # the same name in several classes has to become unique per subject again
    execute <<~SQL.squish
      UPDATE sections s SET name = s.name || ' (Class ' || g.level || ')' FROM grades g
      WHERE g.id = s.grade_id AND EXISTS (SELECT 1 FROM sections o WHERE o.subject_id = s.subject_id AND o.name = s.name AND o.id < s.id)
    SQL
    remove_reference :sections, :grade, foreign_key: true
    add_index :sections, %i[subject_id name], unique: true, name: 'index_sections_on_subject_id_and_name'
    drop_table :subject_grades
  end

  private

  def backfill
    execute <<~SQL.squish
      INSERT INTO subject_grades (subject_id, grade_id, created_at, updated_at)
      SELECT s.id, g.id, NOW(), NOW() FROM subjects s CROSS JOIN grades g WHERE g.level IN (11, 12)
    SQL
    # a chapter that was already tied to classes keeps its subject linked to them
    execute <<~SQL.squish
      INSERT INTO subject_grades (subject_id, grade_id, created_at, updated_at)
      SELECT DISTINCT sec.subject_id, cg.grade_id, NOW(), NOW() FROM chapter_grades cg
      JOIN chapters c ON c.id = cg.chapter_id JOIN sections sec ON sec.id = c.section_id
      ON CONFLICT DO NOTHING
    SQL
    home = "COALESCE((SELECT id FROM grades WHERE level = 11), (SELECT id FROM grades ORDER BY level LIMIT 1))"
    execute "UPDATE sections SET grade_id = #{home}"
    execute <<~SQL.squish
      INSERT INTO subject_grades (subject_id, grade_id, created_at, updated_at)
      SELECT DISTINCT subject_id, grade_id, NOW(), NOW() FROM sections WHERE grade_id IS NOT NULL ON CONFLICT DO NOTHING
    SQL
    execute <<~SQL.squish
      INSERT INTO sections (subject_id, grade_id, name, is_default, position, created_at, updated_at)
      SELECT sg.subject_id, sg.grade_id, 'General', TRUE,
             (SELECT COALESCE(MAX(x.position), -1) + 1 FROM sections x WHERE x.subject_id = sg.subject_id AND x.grade_id = sg.grade_id), NOW(), NOW()
      FROM subject_grades sg
      WHERE NOT EXISTS (SELECT 1 FROM sections e WHERE e.subject_id = sg.subject_id AND e.grade_id = sg.grade_id)
    SQL
  end
end
