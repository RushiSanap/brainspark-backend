# Part-wise timing: a part can share its timer with the part above it. Parts chained that way form one timing block that runs
# on the first part's duration (the later parts keep no duration of their own).
class AddSharesTimerToExamParts < ActiveRecord::Migration[8.1]
  def change
    add_column :exam_parts, :shares_timer, :boolean, default: false, null: false
  end
end
