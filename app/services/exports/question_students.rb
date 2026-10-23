module Exports
  # Drill-down list of one question as xlsx or csv. rows: AnalyticsDrilldownRowSerializer hashes.
  class QuestionStudents < BaseService
    HEADERS = ['Student', 'Roll no.', 'Batch', 'Location', 'Chosen', 'Numeric answer', 'Outcome', 'Marks', 'Time spent (s)'].freeze

    def initialize(exam:, number:, rows:, format:)
      super()
      @exam = exam
      @number = number
      @rows = rows
      @format = format
    end

    def call
      table = @rows.map do |r|
        [r.dig(:student, :name), r.dig(:student, :roll_number), r.dig(:batch, :name), r[:location], r[:selected_options].join(','),
         r[:numeric_value], r[:outcome], r[:marks_awarded], r[:time_spent_seconds]]
      end
      return XlsxBuilder.csv(HEADERS, table) if @format == 'csv'

      XlsxBuilder.build([{ name: "Q#{@number}", title: "Question #{@number} - #{@exam.title}", headers: HEADERS, rows: table }])
    end
  end
end
