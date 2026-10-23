# Raised when a student tries to act on an exam/attempt outside what the exam rules allow.
class ExamRuleError < StandardError
  attr_reader :code

  def initialize(message, code: 'exam_rule')
    @code = code
    super(message)
  end
end
