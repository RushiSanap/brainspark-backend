# An admin who also teaches keeps one admin account: this flag lists them with the teachers, so they can be given subjects and
# class assignments. Only meaningful for admins; it is cleared for every other role.
class AddAlsoTeachesToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :also_teaches, :boolean, null: false, default: false
  end
end
