# Compact row for user tables. Never includes credentials.
class UserListSerializer < BaseSerializer
  def as_json(*)
    data = {
      id: object.id,
      username: object.username,
      name: object.name,
      role: object.role,
      email: object.email,
      mobile: object.mobile,
      active: object.active,
      last_login_at: time(object.last_login_at),
      photo_url: FileUrl.for(object.photo)
    }
    data[:student] = student_data if object.student?
    data[:also_teaches] = object.also_teaches if object.admin?
    data[:teacher] = teacher_data if object.teaches?
    data
  end

  private

  def student_data
    profile = object.student_profile
    return nil unless profile

    batch = profile.batch
    course = batch&.course
    {
      roll_number: profile.roll_number,
      parent_name: profile.parent_name,
      parent_mobile: profile.parent_mobile,
      extra_time_percent: profile.extra_time_percent,
      batch: batch && { id: batch.id, name: batch.name, batch_type: batch.batch_type, academic_year: batch.academic_year },
      course: course && { id: course.id, name: course.name },
      grade: course && GradeSerializer.new(course.grade).as_json,
      location: course && { id: course.location.id, name: course.location.name }
    }
  end

  def teacher_data
    {
      subject_ids: object.teacher_subjects.map(&:subject_id),
      assignments: object.teaching_assignments.map { |a| { subject_id: a.subject_id, course_id: a.course_id, batch_id: a.batch_id } },
      class_count: object.teaching_assignments.map(&:course_id).uniq.size
    }
  end
end
