module Organisation
  # Replaces the classes a teacher teaches, subject by subject. `assignments` is
  # [{ subject_id:, targets: [{ course_id:, batch_id: }] }] (`course_ids: [..]` is shorthand for whole classes); a target
  # without a batch is the whole class. Every listed subject gets exactly those targets (an empty list clears it), and
  # subjects not listed are left alone. All or nothing. A subject in a class (or batch) has one teacher: taking one
  # another teacher already has for that subject raises ConflictError (409) naming that teacher.
  class SaveTeacherAssignments < BaseService
    Result = Struct.new(:changeset, keyword_init: true)

    def initialize(teacher:, assignments:)
      super()
      @teacher = teacher
      @assignments = Array(assignments).map { |a| a.to_h.with_indifferent_access }
    end

    def call
      raise UnprocessableError, 'Only teachers (or admins who also teach) can be assigned to classes.' unless @teacher.teaches?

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
        [subject, targets_for(subject, entry)]
      end
    end

    # [[course, batch_or_nil], ...] without repeats
    def targets_for(subject, entry)
      pairs = Array(entry[:targets]).map { |t| t.to_h.with_indifferent_access.values_at(:course_id, :batch_id) }
      pairs += Array(entry[:course_ids]).map { |id| [id, nil] }
      pairs = pairs.map { |course_id, batch_id| [course_id.presence&.to_i, batch_id.presence&.to_i] }.uniq
      raise UnprocessableError, 'Choose a class.' if pairs.any? { |course_id, _| course_id.nil? }

      courses = courses_for(pairs.map(&:first).uniq)
      batches = batches_for(pairs.filter_map(&:last).uniq)
      targets = pairs.map { |course_id, batch_id| [courses[course_id], batches[batch_id]] }
      check_own_overlap!(subject, targets)
      targets
    end

    def courses_for(ids)
      courses = Course.includes(:grade, :location).where(id: ids).index_by(&:id)
      missing = ids - courses.keys
      raise UnprocessableError, "Unknown class ids: #{missing.join(', ')}." if missing.any?

      courses
    end

    def batches_for(ids)
      batches = Batch.where(id: ids).index_by(&:id)
      missing = ids - batches.keys
      raise UnprocessableError, "Unknown batch ids: #{missing.join(', ')}." if missing.any?

      batches
    end

    # the same class both whole and by batch would clash with itself
    def check_own_overlap!(subject, targets)
      targets.group_by { |course, _| course.id }.each_value do |rows|
        next unless rows.any? { |_, batch| batch.nil? } && rows.size > 1

        raise UnprocessableError,
              "Choose either the whole class or specific batches for #{subject.name} in #{TeachingError.class_label(rows.first.first)}."
      end
    end

    def sync(subject, targets, changeset)
      unless @teacher.teacher_subjects.exists?(subject_id: subject.id)
        raise UnprocessableError, "#{@teacher.name} does not teach #{subject.name}. Add the subject to the teacher first."
      end

      mine = @teacher.teaching_assignments.where(subject_id: subject.id).to_a
      current = mine.map { |a| [a.course_id, a.batch_id] }
      wanted = targets.map { |course, batch| [course.id, batch&.id] }
      mine.reject { |a| wanted.include?([a.course_id, a.batch_id]) }.each(&:destroy!)
      targets.reject { |course, batch| current.include?([course.id, batch&.id]) }.each { |course, batch| add(subject, course, batch) }
      return if current.sort_by(&:to_s) == wanted.sort_by(&:to_s)

      changeset["assignments.#{subject.name}"] =
        [current.sort_by(&:to_s), wanted.sort_by(&:to_s)]
    end

    def add(subject, course, batch)
      holder = overlapping_holder(subject, course, batch)
      raise TeachingError.taken(subject, course, holder.teacher, holder.batch) if holder

      @teacher.teaching_assignments.create!(subject: subject, course: course, batch: batch)
    rescue ActiveRecord::RecordInvalid => e
      raise UnprocessableError, e.record.errors.full_messages.to_sentence
    end

    # another teacher's row that overlaps what is being taken (the whole class overlaps every batch of it)
    def overlapping_holder(subject, course, batch)
      rows = TeachingAssignment.includes(:teacher, :batch).where(subject_id: subject.id,
                                                                 course_id: course.id).where.not(teacher_id: @teacher.id)
      rows = rows.where(batch_id: [nil, batch.id]) if batch
      rows.first
    end
  end
end
