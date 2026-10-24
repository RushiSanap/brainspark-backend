# options: counts: { class_count:, batch_count: } (optional precomputed hash, avoids N+1 on lists)
# `grades` are the classes the location offers, `class_grade_ids` the ones already set up as a class there. Load
# `location_grades -> grade` and `courses` to avoid N+1 queries on lists.
class LocationSerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
    counts = options[:counts] || {}
    grades = object.location_grades.map(&:grade).sort_by(&:level)
    {
      id: object.id,
      name: object.name,
      code: object.code,
      city: object.city,
      address: object.address,
      active: object.active,
      grade_ids: grades.map(&:id),
      grades: grades.map { |g| GradeSerializer.new(g).as_json },
      class_grade_ids: object.courses.map(&:grade_id).sort,
      class_count: counts.fetch(:class_count) { object.courses.size },
      batch_count: counts.fetch(:batch_count) { object.batches.where(default_batch: false).count },
      student_count: counts.fetch(:student_count) { student_count }
    }
  end

  private

  def student_count
    StudentProfile.joins(:user, batch: :course).where(users: { active: true }, courses: { location_id: object.id }).count
  end
end
