module Organisation
  # The wording shared by the teacher-assignment services.
  module TeachingError
    module_function

    def class_label(course)
      "#{course.grade.name} · #{course.location.name}"
    end

    def taken(subject, course, teacher)
      ConflictError.new("#{subject.name} in #{class_label(course)} is already taught by #{teacher.name}.")
    end
  end
end
