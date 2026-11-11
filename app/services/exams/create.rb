module Exams
  # POST /exams - creates a draft. Accepts exam attributes, optional `parts`, and optional `template_id` (a saved or
  # built-in template whose pattern fills in whatever the request leaves out). For single-subject categories a
  # `subject_id` creates the one part for you.
  class Create < BaseService
    def initialize(user:, attrs:, parts: nil, template: nil, subject_id: nil, grade_ids: nil) # rubocop:disable Metrics/ParameterLists
      super()
      @user = user
      @access = Access.new(user)
      @attrs = Schedule.parse_times(attrs.to_h.symbolize_keys.slice(*Attributes.permitted(user)))
      @parts = parts
      @template = template
      @subject_id = subject_id
      @grade_ids = grade_ids
    end

    def call
      raise CanCan::AccessDenied unless @access.staff?

      Exam.transaction do
        template_attrs = @template ? TemplateConfig.exam_attributes(@template[:config]) : {}
        exam = Exam.new(template_attrs.merge(@attrs).merge(creator: @user))
        check_target!(exam)
        ScopeRules.call(exam: exam, grade_ids: @grade_ids)
        Marking.reconcile!(exam, @attrs.keys & %i[total_questions total_marks marks_per_question])
        Schedule.fill_defaults(exam)
        exam.save!
        parts = part_list(exam)
        ReplaceParts.call(exam: exam, user: @user, parts: parts) if parts.present?
        exam.reload
      end
    end

    private

    def part_list(exam)
      return @parts if @parts.present?
      return TemplateConfig.part_attributes(@template[:config]) if @template

      return nil unless @subject_id.present? && Attributes::SINGLE_SUBJECT_CATEGORIES.include?(exam.category)

      subject = Subject.unscoped.find(@subject_id)
      [{ name: subject.name, subject_id: subject.id, question_count: exam.total_questions }]
    end

    def check_target!(exam)
      return unless exam.target_exam_id

      raise UnprocessableError, 'Unknown target exam.' unless TargetExam.unscoped.exists?(exam.target_exam_id)
    end
  end
end
