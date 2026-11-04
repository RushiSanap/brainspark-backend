class UserSerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/AbcSize
    data = {
      id: object.id,
      username: object.username,
      name: object.name,
      role: object.role,
      email: object.email,
      mobile: object.mobile,
      active: object.active,
      must_change_password: object.must_change_password,
      last_login_at: time(object.last_login_at),
      created_at: time(object.created_at),
      photo_url: FileUrl.for(object.photo)
    }
    data[:student] = student_data if object.student? && object.student_profile
    data[:also_teaches] = object.also_teaches if object.admin?
    data[:teacher] = teacher_data if object.teaches?
    data
  end

  private

  def student_data
    profile = object.student_profile
    batch = profile.batch
    {
      roll_number: profile.roll_number,
      date_of_birth: profile.date_of_birth,
      gender: profile.gender,
      parent_name: profile.parent_name,
      parent_mobile: profile.parent_mobile,
      parent_email: profile.parent_email,
      extra_time_percent: profile.extra_time_percent,
      notes: profile.notes,
      batch: batch && batch_data(batch)
    }
  end

  def batch_data(batch)
    course = batch.course
    {
      id: batch.id, name: batch.name, batch_type: batch.batch_type, academic_year: batch.academic_year,
      course: { id: course.id, name: course.name },
      grade: { id: course.grade.id, level: course.grade.level, name: course.grade.name },
      location: { id: course.location.id, name: course.location.name }
    }
  end

  def teacher_data
    {
      subject_ids: object.teacher_subjects.map(&:subject_id),
      assignments: object.teaching_assignments.map { |a| { subject_id: a.subject_id, course_id: a.course_id, batch_id: a.batch_id } },
      class_count: object.teaching_assignments.map(&:course_id).uniq.size,
      # worked out from the assignments: the batches of their classes that study their subject (read only)
      batch_ids: object.teaching_batch_ids
    }
  end
end
