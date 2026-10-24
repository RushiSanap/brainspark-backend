# The classes a location offers (chosen when the location is created or edited) are now kept apart from the classes
# that have been set up there (a Course). Add class then offers the classes a location offers that have no class yet.
# Every class that exists today counts as offered.
class CreateLocationGrades < ActiveRecord::Migration[8.1]
  def up
    create_table :location_grades do |t|
      t.references :location, null: false, foreign_key: true
      t.references :grade, null: false, foreign_key: true
      t.timestamps
    end
    add_index :location_grades, %i[location_id grade_id], unique: true
    execute <<~SQL.squish
      INSERT INTO location_grades (location_id, grade_id, created_at, updated_at)
      SELECT DISTINCT location_id, grade_id, NOW(), NOW() FROM courses
    SQL
  end

  def down
    drop_table :location_grades
  end
end
