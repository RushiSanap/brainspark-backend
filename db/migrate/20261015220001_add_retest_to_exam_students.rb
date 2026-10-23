# Retests (analytics/monitoring area): lets staff open one more attempt for a single student.
#   retest_attempt_number - the attempt_number the student may start next (nil = no retest pending)
#   retest_allowed_from   - when staff granted it
class AddRetestToExamStudents < ActiveRecord::Migration[8.1]
  def change
    add_column :exam_students, :retest_attempt_number, :integer
    add_column :exam_students, :retest_allowed_from, :datetime
  end
end
