# An exam knows its class(es) and, for subject / section / chapter / topic tests, how far down the syllabus it goes (the scope).
class AddClassAndScopeToExams < ActiveRecord::Migration[8.1]
  def change
    add_reference :exams, :scope_subject, foreign_key: { to_table: :subjects }
    add_reference :exams, :scope_section, foreign_key: { to_table: :sections }
    add_reference :exams, :scope_chapter, foreign_key: { to_table: :chapters }
    add_reference :exams, :scope_topic, foreign_key: { to_table: :topics }

    create_table :exam_grades do |t|
      t.references :exam, null: false, foreign_key: true
      t.references :grade, null: false, foreign_key: true
      t.timestamps
    end
    add_index :exam_grades, %i[exam_id grade_id], unique: true
  end
end
