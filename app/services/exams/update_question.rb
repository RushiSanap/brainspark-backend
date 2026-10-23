module Exams
  # PATCH /exams/:id/questions/:id { marks, negative_marks, reset } and POST .../lock | unlock.
  class UpdateQuestion < BaseService
    def initialize(exam:, user:, exam_question_id:, attrs: {}, lock: nil)
      super()
      @exam = exam
      @access = Access.new(user)
      @id = exam_question_id
      @attrs = attrs.to_h.symbolize_keys
      @lock = lock
    end

    def call
      @access.authorize!(@exam)
      Guard.draft!(@exam)
      eq = @exam.exam_questions.find(@id)
      eq.update!(locked: @lock) unless @lock.nil?
      update_marks(eq) if @attrs.slice(:marks, :negative_marks, :reset).any?
      eq
    end

    private

    def update_marks(exam_question)
      if ActiveModel::Type::Boolean.new.cast(@attrs[:reset])
        defaults = Marking.question_defaults(@exam, exam_question.exam_part, exam_question.question)
        exam_question.update!(defaults.merge(marks_overridden: false))
        return
      end
      changes = @attrs.slice(:marks, :negative_marks).transform_values { |v| Float(v.to_s) }
      raise UnprocessableError, 'Marks must not be negative.' if changes.values.any?(&:negative?)

      exam_question.update!(changes.merge(marks_overridden: true))
    rescue ArgumentError
      raise UnprocessableError, 'Marks must be numbers.'
    end
  end
end
