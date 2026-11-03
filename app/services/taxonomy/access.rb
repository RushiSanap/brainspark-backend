module Taxonomy
  # Who may change which part of the syllabus.
  #   admin   - everything
  #   teacher - sections, chapters and topics (and copying a syllabus into a class) for the subjects they teach, in the
  #             classes they are assigned to for that subject, where the subject is taught in that class
  #   student - nothing
  # Subjects themselves, the classes linked to them and target exams are admin only.
  class Access
    attr_reader :user

    def initialize(user)
      @user = user
    end

    delegate :admin?, :teacher?, to: :user

    # The [subject_id, grade_id] pairs a teacher may manage. nil means "everything" (admin).
    def pairs
      return nil if admin?
      return Set.new unless teacher?

      @pairs ||= begin
        assigned = user.teaching_assignments.joins(:course).distinct.pluck(:subject_id, 'courses.grade_id')
        taught = SubjectGrade.where(subject_id: assigned.map(&:first), grade_id: assigned.map(&:last)).pluck(:subject_id, :grade_id)
        Set.new(taught & assigned)
      end
    end

    def can_manage?(subject_id, grade_id)
      admin? || (pairs.present? && pairs.include?([subject_id.to_i, grade_id.to_i]))
    end

    def assert!(subject_id, grade_id)
      raise CanCan::AccessDenied unless can_manage?(subject_id, grade_id)
    end

    # The classes of a subject the user may manage, given the classes the subject is taught in.
    def manageable_grade_ids(subject_id, taught_in)
      return taught_in if admin?

      taught_in.select { |grade_id| can_manage?(subject_id, grade_id) }
    end

    # [subject_id, grade_id] of a section, chapter or topic; nil for anything else.
    def self.scope_of(record)
      section = case record
                when Section then record
                when Chapter then record.section
                when Topic then record.chapter&.section
                end
      section && [section.subject_id, section.grade_id]
    end
  end
end
