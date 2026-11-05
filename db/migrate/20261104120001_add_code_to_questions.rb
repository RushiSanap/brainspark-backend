# A short public identifier for each question ("Q" + 5 letters/digits, e.g. Q7K2XA), shown instead of the database id.
class AddCodeToQuestions < ActiveRecord::Migration[8.1]
  class MigrationQuestion < ActiveRecord::Base
    self.table_name = 'questions'
  end

  def up
    add_column :questions, :code, :string, limit: 6
    taken = Set.new
    MigrationQuestion.reset_column_information
    MigrationQuestion.find_each do |question|
      code = loop do
        candidate = "Q#{SecureRandom.alphanumeric(5).upcase}"
        break candidate if taken.add?(candidate)
      end
      question.update_columns(code: code) # rubocop:disable Rails/SkipsModelValidations
    end
    change_column_null :questions, :code, false
    add_index :questions, :code, unique: true
  end

  def down
    remove_column :questions, :code
  end
end
