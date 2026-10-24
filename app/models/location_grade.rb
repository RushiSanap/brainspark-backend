# A class (grade) a location offers. It becomes a Course (a class set up with batches or subjects) when the admin adds it.
class LocationGrade < ApplicationRecord
  belongs_to :location
  belongs_to :grade

  validates :grade_id, uniqueness: { scope: :location_id }
end
