module Exams
  # Small helpers for "is this exam still editable" rules.
  module Guard
    module_function

    def draft!(exam, what = 'Questions and marks')
      return if exam.draft?

      raise UnprocessableError, "#{what} are frozen once the exam is published."
    end
  end
end
