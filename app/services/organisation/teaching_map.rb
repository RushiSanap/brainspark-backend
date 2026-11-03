module Organisation
  # Who teaches what, where: one row per subject in a class (a class at a location) with its teacher. With
  # `status: 'unassigned'` (or 'all') it also lists the subjects a class studies that nobody teaches yet.
  #   params: subject_id, location_id, grade_id, course_id, teacher_id (one value or comma separated), q, status
  # A teacher who takes only some batches of a class has one row per batch (with `batch`); a subject with any teacher in a
  # class does not show as unassigned. What a class studies: the subjects of its batches (a class with batches) or its own subjects (a class without).
  class TeachingMap < BaseService
    STATUSES = %w[assigned unassigned all].freeze

    def self.row(subject:, course:, teacher: nil, id: nil, batch: nil)
      {
        id: id,
        subject: { id: subject.id, name: subject.name },
        course: { id: course.id, name: course.name, location: { id: course.location.id, name: course.location.name },
                  grade: GradeSerializer.new(course.grade).as_json },
        batch: batch && { id: batch.id, name: batch.name, batch_type: batch.batch_type },
        teacher: teacher && { id: teacher.id, name: teacher.name, username: teacher.username }
      }
    end

    def initialize(params:)
      super()
      @params = params.to_h.with_indifferent_access
    end

    def call
      status = STATUSES.include?(@params[:status]) ? @params[:status] : 'assigned'
      rows = []
      rows += assigned_rows unless status == 'unassigned'
      rows += unassigned_rows if status != 'assigned'
      rows = rows.select { |r| matches_text?(r) }
      rows.sort_by do |r|
        [r[:subject][:name].downcase, r[:course][:location][:name].downcase, r[:course][:grade][:level], r.dig(:batch, :name).to_s]
      end
    end

    private

    def list(key)
      @params[key].to_s.split(',').filter_map { |v| v.to_i if v.strip.match?(/\A\d+\z/) }
    end

    def assigned_scope
      scope = TeachingAssignment.includes(:teacher, :subject, :batch, course: %i[location grade])
      scope = scope.where(subject_id: list(:subject_id)) if list(:subject_id).any?
      scope = scope.where(teacher_id: list(:teacher_id)) if list(:teacher_id).any?
      scope = scope.where(course_id: list(:course_id)) if list(:course_id).any?
      scope = scope.joins(:course).where(courses: { location_id: list(:location_id) }) if list(:location_id).any?
      scope = scope.joins(:course).where(courses: { grade_id: list(:grade_id) }) if list(:grade_id).any?
      scope
    end

    def assigned_rows
      assigned_scope.map { |a| self.class.row(subject: a.subject, course: a.course, teacher: a.teacher, id: a.id, batch: a.batch) }
    end

    def unassigned_rows
      return [] if list(:teacher_id).any? # a teacher filter only makes sense for classes that have a teacher

      taken = TeachingAssignment.pluck(:subject_id, :course_id).to_set
      studied_subjects.flat_map do |course, subjects|
        missing = subjects.reject { |s| taken.include?([s.id, course.id]) || excluded_subject?(s) }
        missing.map { |s| self.class.row(subject: s, course: course) }
      end
    end

    def excluded_subject?(subject)
      list(:subject_id).any? && list(:subject_id).exclude?(subject.id)
    end

    def studied_subjects
      courses = Course.active.includes(:location, :grade, :subjects, batches: :subjects)
      courses = courses.where(id: list(:course_id)) if list(:course_id).any?
      courses = courses.where(location_id: list(:location_id)) if list(:location_id).any?
      courses = courses.where(grade_id: list(:grade_id)) if list(:grade_id).any?
      courses.map { |c| [c, subjects_of(c)] }
    end

    def subjects_of(course)
      return course.subjects.to_a unless course.has_batches

      course.batches.select { |b| !b.default_batch && b.active }.flat_map(&:subjects).uniq(&:id)
    end

    def matches_text?(row)
      term = @params[:q].to_s.strip.downcase
      return true if term.empty?

      [row[:subject][:name], row.dig(:teacher, :name), row.dig(:teacher, :username)].compact.any? { |t| t.downcase.include?(term) }
    end
  end
end
