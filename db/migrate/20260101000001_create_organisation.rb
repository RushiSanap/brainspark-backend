class CreateOrganisation < ActiveRecord::Migration[8.1]
  def change
    enable_extension 'pg_trgm'

    create_table :locations do |t|
      t.string :name, null: false
      t.string :code
      t.string :city
      t.text :address
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :locations, 'lower(name)', unique: true, name: 'index_locations_on_lower_name'

    create_table :grades do |t|
      t.integer :level, null: false
      t.string :name, null: false
      t.timestamps
    end
    add_index :grades, :level, unique: true

    create_table :courses do |t|
      t.references :location, null: false, foreign_key: true
      t.references :grade, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description
      t.boolean :active, null: false, default: true
      t.timestamps
    end

    create_table :batches do |t|
      t.references :course, null: false, foreign_key: true
      t.string :name, null: false
      t.string :batch_type, null: false, default: 'standard' # standard | regular | integrated
      t.string :academic_year, null: false
      t.boolean :active, null: false, default: true
      t.date :starts_on
      t.date :ends_on
      t.timestamps
    end
    add_index :batches, %i[course_id name academic_year], unique: true
  end
end
