module Users
  # Moves students to another batch (kind: 'move') or promotes them to the next class (kind: 'promote').
  # All-or-nothing. Keeps enrollment history and re-syncs exam rosters. Returns Result with per-student changes.
  #   Users::MoveStudents.call(student_ids: [1,2], batch_id: 7)
  #   Users::MoveStudents.call(from_batch_id: 3, to_batch_id: 9, student_ids: nil, kind: 'promote')
  class MoveStudents < BaseService
    Result = Struct.new(:target_batch, :changes, :unchanged, keyword_init: true)

    def initialize(to_batch_id:, student_ids: nil, from_batch_id: nil, kind: 'move')
      super()
      @to_batch_id = to_batch_id
      @student_ids = Array(student_ids).compact_blank.map(&:to_i).uniq
      @from_batch_id = from_batch_id
      @kind = kind
    end

    def call
      target = Batch.includes(course: :grade).find_by(id: @to_batch_id) || raise(UnprocessableError, 'The target batch does not exist.')
      students = load_students(target)
      changes = []
      unchanged = 0
      ActiveRecord::Base.transaction do
        students.each do |student|
          profile = student.student_profile
          from = profile.batch_id
          if AssignBatch.call(profile: profile, batch: target)
            changes << { student: student, from_batch_id: from, to_batch_id: target.id }
          else
            unchanged += 1
          end
        rescue ActiveRecord::RecordInvalid => e
          raise UnprocessableError, "#{student.name}: #{e.record.errors.full_messages.to_sentence}"
        end
      end
      changes.each { |c| Exams::SyncRoster.call(student: c[:student]) }
      Result.new(target_batch: target, changes: changes, unchanged: unchanged)
    end

    private

    def load_students(target)
      @kind == 'promote' ? promotion_students(target) : selected_students
    end

    def selected_students
      raise UnprocessableError, 'Select at least one student.' if @student_ids.empty?

      students = User.where(id: @student_ids, role: 'student').includes(:student_profile).to_a
      missing = @student_ids - students.map(&:id)
      raise UnprocessableError, "Not students: #{missing.join(', ')}." if missing.any?
      raise UnprocessableError, 'Some students are inactive. Reactivate them before moving.' if students.any? { |s| !s.active }

      students.select(&:student_profile)
    end

    def promotion_students(target)
      from = Batch.includes(course: :grade).find_by(id: @from_batch_id) || raise(UnprocessableError, 'The source batch does not exist.')
      raise UnprocessableError, 'Source and target batch are the same.' if from.id == target.id
      unless target.course.grade.level > from.course.grade.level
        raise UnprocessableError, 'The target batch must be in a higher class than the source batch. Use move for same-class changes.'
      end

      scope = User.where(role: 'student', active: true).joins(:student_profile).where(student_profiles: { batch_id: from.id })
      if @student_ids.any?
        scope = scope.where(id: @student_ids)
        outside = @student_ids - scope.pluck(:id)
        raise UnprocessableError, "Students not (active) in the source batch: #{outside.join(', ')}." if outside.any?
      end
      raise UnprocessableError, 'There are no active students to promote in the source batch.' if scope.none?

      scope.includes(:student_profile).to_a
    end
  end
end
