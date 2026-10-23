module Student
  # Finds the exam / attempt / result a student asks about and enforces publication. Ownership is by construction:
  # only the student's own attempts are ever looked up.
  class ResultContext
    attr_reader :exam, :attempt, :result, :visibility

    def self.load(student:, exam_id:, require_result: true)
      new(student, exam_id).tap { |c| c.send(:load!, require_result) }
    end

    def initialize(student, exam_id)
      @student = student
      @exam_id = exam_id
    end

    private

    def load!(require_result)
      @exam = Exam.where(is_demo: false, status: 'published').find(@exam_id)
      @attempt = Attempt.where(exam_id: @exam.id, student_id: @student.id, status: %w[submitted auto_submitted])
                        .order(attempt_number: :desc).first
      raise ActiveRecord::RecordNotFound, 'No result for this exam.' unless @attempt

      @visibility = Results::Visibility.new(@exam)
      unless @visibility.published?
        raise ExamRuleError.new('Results for this exam have not been published yet.',
                                code: 'results_not_published')
      end

      @result = @attempt.result
      raise ExamRuleError.new('Your result is still being calculated.', code: 'result_pending') if require_result && @result.nil?
    end
  end
end
