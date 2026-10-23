# Exam builder additions (all additive):
# - per-part marking (e.g. MHT-CET Maths at +2 while the rest of the paper is +1)
# - exam_questions.marks_overridden so draft re-marking never clobbers hand-edited marks
# - exam_students reminder bookkeeping (ExamReminderJob sends each reminder once per student)
# - class assignments may be limited by location, so one class can have one row per location
class ExamBuilderAdditions < ActiveRecord::Migration[8.1]
  def change
    add_column :exam_parts, :marks_per_question, :decimal, precision: 8, scale: 2
    add_column :exam_parts, :negative_marks, :decimal, precision: 8, scale: 2
    add_column :exam_questions, :marks_overridden, :boolean, null: false, default: false
    add_column :exam_students, :reminder_24h_sent_at, :datetime
    add_column :exam_students, :reminder_1h_sent_at, :datetime

    remove_index :exam_assignments, name: 'index_exam_assignments_unique_target', column: %i[exam_id assignable_type assignable_id], unique: true
    add_index :exam_assignments, 'exam_id, assignable_type, assignable_id, COALESCE(location_id, 0)',
              unique: true, name: 'index_exam_assignments_unique_target'
  end
end
