class TeacherBatch < ApplicationRecord
  belongs_to :teacher, class_name: 'User'
  belongs_to :batch
end
