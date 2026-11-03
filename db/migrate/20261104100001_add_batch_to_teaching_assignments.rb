# A teaching assignment can now be narrowed to one batch of the class (PCM, Regular). No batch means the whole class,
# which is what every existing assignment is. A subject has one teacher per batch, and one for the whole class.
class AddBatchToTeachingAssignments < ActiveRecord::Migration[8.1]
  def change
    add_reference :teaching_assignments, :batch, null: true, foreign_key: true
    remove_index :teaching_assignments, name: 'index_teaching_assignments_one_teacher', column: %i[subject_id course_id], unique: true
    add_index :teaching_assignments, %i[subject_id course_id], unique: true, where: 'batch_id IS NULL',
                                                               name: 'index_teaching_assignments_one_teacher_per_class'
    add_index :teaching_assignments, %i[subject_id batch_id], unique: true, where: 'batch_id IS NOT NULL',
                                                              name: 'index_teaching_assignments_one_teacher_per_batch'
  end
end
