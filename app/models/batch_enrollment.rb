class BatchEnrollment < ApplicationRecord
  belongs_to :student_profile
  belongs_to :batch
end
