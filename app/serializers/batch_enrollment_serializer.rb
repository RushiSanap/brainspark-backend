# object: BatchEnrollment (loaded with batch -> course -> location/grade)
class BatchEnrollmentSerializer < BaseSerializer
  def as_json(*)
    {
      id: object.id,
      batch: BatchSerializer.new(object.batch, **options).as_json,
      started_on: object.started_on,
      ended_on: object.ended_on,
      current: object.ended_on.nil?
    }
  end
end
