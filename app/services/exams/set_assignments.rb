module Exams
  # PUT /exams/:id/assignments { grade_ids, batch_ids, student_ids, location_ids }
  # Replaces the assignment rows of every key that is present (omitted keys are left alone; [] clears).
  # `location_ids` limit the class rows: one row per grade per location (no locations = the class everywhere).
  # Teachers may only assign their own batches (and students in them); they cannot assign whole classes.
  # On a published exam the roster is re-synced right away and newly reached students are notified.
  class SetAssignments < BaseService
    KEYS = { 'Grade' => :grade_ids, 'Batch' => :batch_ids, 'User' => :student_ids }.freeze

    def initialize(exam:, user:, params:)
      super()
      @exam = exam
      @user = user
      @access = Access.new(user)
      @params = params.to_h.symbolize_keys
    end

    def call
      @access.authorize!(@exam)
      raise UnprocessableError, 'A cancelled exam cannot be assigned.' if @exam.cancelled?
      raise UnprocessableError, 'This exam has finished.' if @exam.published? && @exam.phase == 'closed'

      validate!
      Exam.transaction do
        @exam.lock!
        replace_rows
        @result = @exam.published? ? SyncRoster.call(exam: @exam) : nil
      end
      notify_added
      @exam.assignments.reload
    end

    private

    def ids(key)
      Array(@params[key]).map { |v| Integer(v.to_s, 10) }.uniq
    rescue ArgumentError
      raise UnprocessableError, "#{key} must be a list of ids."
    end

    def validate!
      grades = ids(:grade_ids)
      batches = ids(:batch_ids)
      students = ids(:student_ids)
      locations = ids(:location_ids)
      raise UnprocessableError, 'location_ids can only be used together with grade_ids.' if locations.any? && grades.empty?
      raise UnprocessableError, 'Unknown class.' if Grade.unscoped.where(id: grades).count != grades.size
      raise UnprocessableError, 'Unknown batch.' if Batch.where(id: batches).count != batches.size
      raise UnprocessableError, 'Unknown location.' if Location.where(id: locations).count != locations.size

      active_students = User.active.where(role: 'student', id: students).count
      raise UnprocessableError, 'Some students do not exist, are inactive or are not students.' if active_students != students.size

      authorize_teacher!(grades, locations, batches, students)
    end

    def authorize_teacher!(grades, locations, batches, students)
      return if @access.admin?

      raise CanCan::AccessDenied if grades.any? || locations.any?

      @access.assert_batches!(batches)
      student_batches = StudentProfile.where(user_id: students).pluck(:batch_id)
      @access.assert_batches!(student_batches)
    end

    def desired_rows
      rows = []
      locations = ids(:location_ids)
      ids(:grade_ids).each do |grade_id|
        (locations.presence || [nil]).each { |loc| rows << ['Grade', grade_id, loc] }
      end
      ids(:batch_ids).each { |id| rows << ['Batch', id, nil] }
      ids(:student_ids).each { |id| rows << ['User', id, nil] }
      rows
    end

    def replace_rows
      touched = KEYS.select { |_type, key| @params.key?(key) }.keys
      desired = desired_rows.select { |type, _id, _loc| touched.include?(type) }
      current = @exam.assignments.where(assignable_type: touched).to_a
      keep = desired.to_set
      current.each { |row| row.destroy! unless keep.delete?([row.assignable_type, row.assignable_id, row.location_id]) }
      keep.each { |type, id, loc| @exam.assignments.create!(assignable_type: type, assignable_id: id, location_id: loc) }
    end

    def notify_added
      return unless @result&.added&.any?

      Messages.broadcast(@exam, kind: 'exam_scheduled', title: "New exam: #{@exam.title}", body: Messages.scheduled_body(@exam),
                                student_ids: @result.added)
    end
  end
end
