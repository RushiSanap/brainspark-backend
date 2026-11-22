# Locations get a code like questions do; a code is unique when it is set. Existing codes (KOT, SIN ...) are kept as they are.
class AddUniqueIndexToLocationCodes < ActiveRecord::Migration[8.1]
  def change
    add_index :locations, :code, unique: true
  end
end
