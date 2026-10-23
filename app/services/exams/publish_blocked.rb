module Exams
  # Raised when validation errors block publishing. `report` carries every check.
  class PublishBlocked < UnprocessableError
    attr_reader :report

    def initialize(report)
      @report = report
      super(report.errors.pluck(:message))
    end
  end
end
