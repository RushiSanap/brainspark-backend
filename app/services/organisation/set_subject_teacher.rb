module Organisation
  # Who teaches a subject in a class: sets the teacher (replacing whoever had it) or, with no teacher, leaves the
  # subject in that class without one. Used by Change / Assign / Unassign in the subject teachers views. This is the
  # whole-class teacher; a teacher who only takes some batches is set from the teacher's Assign classes.
  class SetSubjectTeacher < BaseService
    Result = Struct.new(:assignment, :teacher, :changeset, keyword_init: true)

    def initialize(subject_id:, course_id:, teacher_id:)
      super()
      @subject = Subject.find_by(id: subject_id) || raise(UnprocessableError, 'Choose a subject.')
      @course = Course.includes(:grade, :location).find_by(id: course_id) || raise(UnprocessableError, 'Choose a class.')
      @teacher = teacher_id.present? ? teacher(teacher_id) : nil
    end

    def call
      current = TeachingAssignment.find_by(subject_id: @subject.id, course_id: @course.id, batch_id: nil)
      changeset = { "#{@subject.name} in #{TeachingError.class_label(@course)}" => [current&.teacher_id, @teacher&.id] }
      return clear(current, changeset) if @teacher.nil?

      assignment = current || TeachingAssignment.new(subject: @subject, course: @course)
      assignment.teacher = @teacher
      assignment.save!
      Result.new(assignment: assignment, teacher: @teacher, changeset: current&.teacher_id == @teacher.id ? {} : changeset)
    rescue ActiveRecord::RecordInvalid => e
      raise UnprocessableError, e.record.errors.full_messages.to_sentence
    rescue ActiveRecord::RecordNotUnique
      raise ConflictError, 'Someone else changed this at the same time. Reload and try again.'
    end

    private

    def clear(current, changeset)
      current&.destroy!
      Result.new(assignment: nil, teacher: nil, changeset: current ? changeset : {})
    end

    def teacher(id)
      user = User.find_by(id: id, role: 'teacher') || raise(UnprocessableError, 'Choose a teacher.')
      unless user.teacher_subjects.exists?(subject_id: @subject.id)
        raise UnprocessableError, "#{user.name} does not teach #{@subject.name}. Add the subject to the teacher first."
      end

      user
    end
  end
end
