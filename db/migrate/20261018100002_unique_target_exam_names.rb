class UniqueTargetExamNames < ActiveRecord::Migration[8.1]
  def change
    add_index :target_exams, 'lower(name)', unique: true, name: 'index_target_exams_on_lower_name'
  end
end
