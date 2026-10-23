module Exams
  # Contract:
  #   Exams::SyncRoster.call(student: User)  -> adds the student to every published, not-yet-closed exam that is assigned to
  #     their class/batch (or to them individually) and whose hard login time has not passed, and removes them from
  #     such exams that no longer apply (never when they already have an attempt). New exams notify the student.
  #   Exams::SyncRoster.call(exam: Exam)     -> rebuilds the whole roster of one exam from its assignments.
  # Other areas call this after creating/moving/promoting students. Safe to call repeatedly.
  #
  # Rules: per-student overrides (compensatory minutes, window/hard overrides, allow_past_hard_end, retests) on rows that
  # stay are untouched; students with an attempt are never removed; rows added by someone other than the assignment
  # (source other than 'assignment'/'individual', e.g. a manual retest) are never removed by a sync.
  # Returns a Result with the student ids that were added and removed.
  class SyncRoster < BaseService
    Result = Struct.new(:added, :removed, keyword_init: true)
    AUTO_SOURCES = %w[assignment individual].freeze

    def initialize(student: nil, exam: nil)
      super()
      @student = student
      @exam = exam
    end

    def call
      return sync_exam(@exam) if @exam
      return sync_student(@student) if @student

      raise ArgumentError, 'pass student: or exam:'
    end

    private

    def sync_exam(exam)
      return Result.new(added: [], removed: []) unless exam.published?

      desired = ResolveRoster.call(exam: exam)
      existing = ExamStudent.where(exam_id: exam.id).index_by(&:student_id)
      added = (desired.keys - existing.keys).filter_map { |id| create_row(exam, id, desired[id]) }
      removed = existing.values.select { |row| removable?(row, desired) }
      removed.each(&:destroy!)
      Result.new(added: added, removed: removed.map(&:student_id))
    end

    def sync_student(student) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/AbcSize
      exams = Exam.upcoming_or_live.to_a
      desired = student.student? && student.active? ? matching_exams(student, exams.map(&:id)) : {}
      existing = ExamStudent.where(student_id: student.id, exam_id: exams.map(&:id)).index_by(&:exam_id)
      added = []
      removed = []
      exams.each do |exam|
        if desired.key?(exam.id)
          added << exam if !existing.key?(exam.id) && create_row(exam, student.id, desired[exam.id])
        elsif existing[exam.id] && removable?(existing[exam.id], {})
          existing[exam.id].destroy!
          removed << exam.id
        end
      end
      notify(added, student)
      Result.new(added: added.map(&:id), removed: removed)
    end

    def create_row(exam, student_id, reasons)
      return nil if exam.hard_login_at && exam.hard_login_at <= Time.current

      source = reasons == ['individual'] ? 'individual' : 'assignment'
      ExamStudent.create!(exam: exam, student_id: student_id, source: source)
      student_id
    end

    def removable?(row, desired)
      return false if desired.key?(row.student_id)
      return false unless AUTO_SOURCES.include?(row.source)

      !Attempt.exists?(exam_id: row.exam_id, student_id: row.student_id)
    end

    # { exam_id => [reasons] } for exams (of the given ids) assigned to this student.
    def matching_exams(student, exam_ids) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      batch = student.student_profile&.batch
      course = batch&.course
      rows = ExamAssignment.where(exam_id: exam_ids).to_a
      rows.each_with_object(Hash.new { |h, k| h[k] = [] }) do |row, found|
        reason = case row.assignable_type
                 when 'User' then 'individual' if row.assignable_id == student.id
                 when 'Batch' then 'batch' if batch && row.assignable_id == batch.id
                 when 'Grade' then 'grade' if grade_match?(row, course)
                 end
        found[row.exam_id] << reason if reason
      end
    end

    def grade_match?(row, course)
      course && row.assignable_id == course.grade_id && (row.location_id.nil? || row.location_id == course.location_id)
    end

    def notify(exams, student)
      exams.each do |exam|
        Notifications::Broadcast.call(users: [student], kind: 'exam_scheduled', title: "New exam: #{exam.title}",
                                      body: Exams::Messages.scheduled_body(exam), data: { exam_id: exam.id }, email: true)
      end
    end
  end
end
