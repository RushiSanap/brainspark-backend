# Expects the batch to be loaded with course -> location/grade and subjects. `student_count` counts active students and
# may be supplied by the query as a `student_count` attribute (see Api::V1::BatchesController) to avoid N+1 queries.
class BatchSerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/AbcSize
    course = object.course
    {
      id: object.id,
      name: object.name,
      batch_type: object.batch_type,
      academic_year: object.academic_year,
      active: object.active,
      default_batch: object.default_batch,
      starts_on: object.starts_on,
      ends_on: object.ends_on,
      course: { id: course.id, name: course.name, has_batches: course.has_batches, has_batch_types: course.has_batch_types },
      grade: GradeSerializer.new(course.grade).as_json,
      location: { id: course.location.id, name: course.location.name },
      subject_ids: object.subjects.map(&:id),
      subjects: object.subjects.map { |s| { id: s.id, name: s.name } },
      student_count: student_count
    }
  end

  private

  def student_count
    return object.attributes['student_count'].to_i if object.has_attribute?(:student_count)

    object.student_profiles.joins(:user).where(users: { active: true }).count
  end
end
