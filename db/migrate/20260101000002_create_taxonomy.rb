class CreateTaxonomy < ActiveRecord::Migration[8.1]
  def change
    create_table :subjects do |t|
      t.string :name, null: false
      t.string :code
      t.integer :position, null: false, default: 0
      t.datetime :archived_at
      t.timestamps
    end
    add_index :subjects, 'lower(name)', unique: true, name: 'index_subjects_on_lower_name'

    create_table :sections do |t|
      t.references :subject, null: false, foreign_key: true
      t.string :name, null: false
      t.boolean :is_default, null: false, default: false
      t.integer :position, null: false, default: 0
      t.datetime :archived_at
      t.timestamps
    end
    add_index :sections, %i[subject_id name], unique: true

    create_table :chapters do |t|
      t.references :section, null: false, foreign_key: true
      t.string :name, null: false
      t.integer :position, null: false, default: 0
      t.datetime :archived_at
      t.timestamps
    end
    add_index :chapters, %i[section_id name], unique: true

    create_table :topics do |t|
      t.references :chapter, null: false, foreign_key: true
      t.string :name, null: false
      t.integer :position, null: false, default: 0
      t.datetime :archived_at
      t.timestamps
    end
    add_index :topics, %i[chapter_id name], unique: true

    create_table :chapter_grades do |t|
      t.references :chapter, null: false, foreign_key: true
      t.references :grade, null: false, foreign_key: true
      t.timestamps
    end
    add_index :chapter_grades, %i[chapter_id grade_id], unique: true

    create_table :course_subjects do |t|
      t.references :course, null: false, foreign_key: true
      t.references :subject, null: false, foreign_key: true
      t.timestamps
    end
    add_index :course_subjects, %i[course_id subject_id], unique: true

    create_table :target_exams do |t|
      t.string :name, null: false
      t.string :code, null: false
      t.integer :position, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :target_exams, :code, unique: true
  end
end
