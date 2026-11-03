# A teacher now teaches a subject in a class (a class at a location), and a subject in a class has one teacher. What a
# teacher can see (students, exams, reports) is worked out from these assignments, so the list of batches kept per
# teacher goes away.
#
# Existing data: for each subject a teacher teaches, every class of their batches whose batches study that subject
# becomes an assignment. If two teachers cover the same subject in the same class, the first one keeps it.
class CreateTeachingAssignments < ActiveRecord::Migration[8.1]
  def up
    create_table :teaching_assignments do |t|
      t.references :teacher, null: false, foreign_key: { to_table: :users }
      t.references :subject, null: false, foreign_key: true
      t.references :course, null: false, foreign_key: true
      t.timestamps
    end
    add_index :teaching_assignments, %i[subject_id course_id], unique: true, name: 'index_teaching_assignments_one_teacher'
    convert_batches
    drop_table :teacher_batches
  end

  def down
    create_table :teacher_batches do |t|
      t.references :teacher, null: false, foreign_key: { to_table: :users }
      t.references :batch, null: false, foreign_key: true
      t.timestamps
    end
    add_index :teacher_batches, %i[teacher_id batch_id], unique: true
    # every batch of an assigned class that studies the assigned subject goes back to its teacher
    execute <<~SQL.squish
      INSERT INTO teacher_batches (teacher_id, batch_id, created_at, updated_at)
      SELECT DISTINCT ta.teacher_id, b.id, NOW(), NOW()
      FROM teaching_assignments ta
      JOIN batches b ON b.course_id = ta.course_id
      JOIN batch_subjects bs ON bs.batch_id = b.id AND bs.subject_id = ta.subject_id
    SQL
    drop_table :teaching_assignments
  end

  private

  def convert_batches
    rows = select_rows(<<~SQL.squish)
      SELECT DISTINCT ts.teacher_id, ts.subject_id, b.course_id
      FROM teacher_subjects ts
      JOIN teacher_batches tb ON tb.teacher_id = ts.teacher_id
      JOIN batches b ON b.id = tb.batch_id
      JOIN batch_subjects bs ON bs.batch_id = b.id AND bs.subject_id = ts.subject_id
      ORDER BY ts.teacher_id, ts.subject_id, b.course_id
    SQL
    taken = {}
    rows.each do |teacher_id, subject_id, course_id|
      if (other = taken[[subject_id, course_id]])
        say "Subject #{subject_id} in class #{course_id}: teacher #{other} keeps it, teacher #{teacher_id} was not assigned", true
        next
      end
      taken[[subject_id, course_id]] = teacher_id
      execute "INSERT INTO teaching_assignments (teacher_id, subject_id, course_id, created_at, updated_at) VALUES (#{teacher_id.to_i}, #{subject_id.to_i}, #{course_id.to_i}, NOW(), NOW())"
    end
  end
end
