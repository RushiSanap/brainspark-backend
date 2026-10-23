class SelectionRule < ApplicationRecord
  belongs_to :exam
  belongs_to :exam_part, optional: true
end
