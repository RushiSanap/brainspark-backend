class Result < ApplicationRecord
  belongs_to :attempt
  belongs_to :exam
  belongs_to :student, class_name: 'User'
  belongs_to :batch, optional: true
  belongs_to :location, optional: true
end
