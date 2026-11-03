module Organisation
  # Replaces the classes a teacher teaches, subject by subject. `assignments` is
  # [{ subject_id:, course_ids: [..] }]; every listed subject gets exactly those classes (an empty list clears it), and
  # subjects not listed are left alone. All or nothing. A subject in a class has one teacher: taking a class another
  # teacher already has for that subject raises ConflictError (409) naming that teacher.
  class SaveTeacherAssignments < BaseService
    Result = Struct.new(:changeset, keyword_init: true)

    def initialize(teacher:, assignments:)
      super()
      @teacher = teacher
      @assignments = Array(assignments).map { |a| a.to_h.with_indifferent_access }
    end

    def call
      raise UnprocessableError, 'Only teachers can be assigned to classes.' unless @teacher.teacher?

      changeset = {}
      ActiveRecord::Base.transaction do
        wanted_by_subject.each { |subject, courses| sync(subject, courses, changeset) }
      end
      @teacher.association(:teaching_assignments).reset
      Result.new(changeset: changeset)
    rescue ActiveRecord::RecordNotUnique
      raise ConflictError, 'Another teacher was assigned to one of these classes a moment ago. Reload and try again.'
    end

    private

    def wanted_by_subject
      @assignments.to_h do |entry|
        subject = Subject.find_by(id: entry[:subject_id]) || raise(UnprocessableError, "Unknown subject id: #{entry[:subject_id]}.")
        [subject, courses_for(Array(entry[:course_ids]).compact_blank.map(&:to_i).uniq)]
      end
    end

    def courses_for(ids)
      courses = Course.includes(:grade, :location).where(id: ids).to_a
      missing = ids - courses.map(&:id)
      raise UnprocessableError, "Unknown class ids: #{missing.join(', ')}." if missing.any?

      courses
    end

    def sync(subject, courses, changeset)
      unless @teacher.teacher_subjects.exists?(subject_id: subject.id)
        raise UnprocessableError, "#{@teacher.name} does not teach #{subject.name}. Add the subject to the teacher first."
      end

      current = @teacher.teaching_assignments.where(subject_id: subject.id).pluck(:course_id)
      wanted = courses.map(&:id)
      @teacher.teaching_assignments.where(subject_id: subject.id).where.not(course_id: wanted).destroy_all
      courses.reject { |c| current.include?(c.id) }.each { |course| add(subject, course) }
      changeset["assignments.#{subject.name}"] = [current.sort, wanted.sort] unless current.sort == wanted.sort
    end

    def add(subject, course)
      holder = TeachingAssignment.includes(:teacher).find_by(subject_id: subject.id, course_id: course.id)
      raise TeachingError.taken(subject, course, holder.teacher) if holder && holder.teacher_id != @teacher.id

      assignment = @teacher.teaching_assignments.build(subject: subject, course: course)
      assignment.save!
    rescue ActiveRecord::RecordInvalid => e
      raise UnprocessableError, e.record.errors.full_messages.to_sentence
    end
  end
end
