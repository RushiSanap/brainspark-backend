class Bookmark < ApplicationRecord
  belongs_to :student, class_name: 'User'
  belongs_to :question
  belongs_to :exam, optional: true
end
