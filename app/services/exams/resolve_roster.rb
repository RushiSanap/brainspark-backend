module Exams
  # Who is the exam assigned to? Merges class (optionally limited by location), batch and individual rows and removes
  # duplicates. Returns { student_id => ['grade', 'batch', 'individual'] } (the ways each student was reached).
  #   Exams::ResolveRoster.call(exam: exam)             # whole exam
  #   Exams::ResolveRoster.call(exam: exam, batch_ids: teacher_batch_ids) # only students of these batches
  class ResolveRoster < BaseService
    # assignments: rows to resolve instead of the exam's saved ones (a draft that is not saved yet)
    def initialize(exam:, batch_ids: nil, assignments: nil)
      super()
      @exam = exam
      @batch_ids = batch_ids
      @assignments = assignments
    end

    def call
      reasons = Hash.new { |h, k| h[k] = [] }
      rows = @assignments || @exam.assignments.to_a
      add(reasons, 'individual', direct(rows))
      add(reasons, 'batch', in_batches(rows))
      add(reasons, 'grade', in_grades(rows))
      reasons.each_value(&:uniq!)
      reasons
    end

    private

    def students
      StudentProfile.joins(:user).merge(User.where(role: 'student', active: true))
    end

    def add(reasons, reason, user_ids)
      user_ids.each { |id| reasons[id] << reason }
    end

    def limited(profiles)
      @batch_ids ? profiles.where(batch_id: @batch_ids) : profiles
    end

    def direct(rows)
      ids = rows.select { |r| r.assignable_type == 'User' }.map(&:assignable_id)
      return [] if ids.empty?

      limited(students.where(user_id: ids)).pluck(:user_id)
    end

    def in_batches(rows)
      ids = rows.select { |r| r.assignable_type == 'Batch' }.map(&:assignable_id)
      return [] if ids.empty?

      limited(students.where(batch_id: ids)).pluck(:user_id)
    end

    def in_grades(rows)
      rows.select { |r| r.assignable_type == 'Grade' }.flat_map do |row|
        scope = students.joins(batch: :course).where(courses: { grade_id: row.assignable_id })
        scope = scope.where(courses: { location_id: row.location_id }) if row.location_id
        limited(scope).pluck(:user_id)
      end
    end
  end
end
