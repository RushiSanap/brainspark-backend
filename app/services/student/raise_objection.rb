module Student
  # A student objects to the answer key of one question after results are published.
  # Rules: exam.allow_objections, before objection_deadline_at (when set), the question was in the student's attempt,
  # one objection per student per question. Notifies the exam creator and admins.
  class RaiseObjection < BaseService
    MAX_REASON = 2000

    def initialize(student:, exam_id:, exam_question_id:, reason:, now: Time.current) # rubocop:disable Lint/MissingSuper
      @student = student
      @exam_id = exam_id
      @exam_question_id = exam_question_id
      @reason = reason.to_s.strip
      @now = now
    end

    def call
      context = ResultContext.load(student: @student, exam_id: @exam_id, require_result: false)
      exam = context.exam
      check_window!(exam)
      exam_question = exam.exam_questions.find(@exam_question_id)
      unless context.attempt.responses.exists?(exam_question_id: exam_question.id)
        raise ActiveRecord::RecordNotFound,
              'Question not found in your attempt'
      end
      raise UnprocessableError, 'Please give a reason for your objection.' if @reason.empty?
      raise UnprocessableError, "The reason is too long (maximum #{MAX_REASON} characters)." if @reason.length > MAX_REASON
      raise ConflictError, 'You have already raised an objection for this question.' if existing?(exam_question)

      objection = Objection.create!(exam_question: exam_question, student: @student, reason: @reason)
      notify_staff(exam, exam_question, objection, context.attempt)
      objection
    end

    private

    def check_window!(exam)
      raise ExamRuleError.new('Objections are not allowed for this exam.', code: 'objections_disabled') unless exam.allow_objections
      return unless exam.objection_deadline_at && @now > exam.objection_deadline_at

      raise ExamRuleError.new('The objection window for this exam is closed.', code: 'objection_deadline_passed')
    end

    def existing?(exam_question)
      Objection.exists?(exam_question_id: exam_question.id, student_id: @student.id)
    end

    def notify_staff(exam, exam_question, objection, attempt)
      number = attempt.question_order.index(exam_question.id).to_i + 1
      recipients = (User.where(role: 'admin').active.to_a + [exam.creator]).uniq
      Notifications::Broadcast.call(users: recipients, kind: 'objection_raised', title: "Objection raised: #{exam.title}",
                                    body: "#{@student.name} objected to question #{number}.", email: false,
                                    data: { exam_id: exam.id, exam_question_id: exam_question.id, objection_id: objection.id })
    end
  end
end
