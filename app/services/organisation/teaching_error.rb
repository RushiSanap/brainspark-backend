module Organisation
  # The wording shared by the teacher-assignment services.
  module TeachingError
    module_function

    def class_label(course)
      "#{course.grade.name} · #{course.location.name}"
    end

    def batch_label(batch)
      type = batch.batch_type == 'standard' ? '' : " (#{batch.batch_type.humanize})"
      "#{batch.name}#{type}"
    end

    def taken(subject, course, teacher, batch = nil)
      where = batch ? "#{class_label(course)} · #{batch_label(batch)}" : class_label(course)
      ConflictError.new("#{subject.name} in #{where} is already taught by #{teacher.name}.")
    end
  end
end
