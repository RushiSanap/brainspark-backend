module Exports
  # A roster list (absent, started, submitted ...) as xlsx. rows: AnalyticsStudentRowSerializer hashes.
  class StudentList < BaseService
    HEADERS = ['Student', 'Roll no.', 'Batch', 'Location', 'Status', 'Started at', 'Submitted at', 'Score', 'Max score', 'Rank'].freeze

    def initialize(exam:, rows:, list:)
      super()
      @exam = exam
      @rows = rows
      @list = list
    end

    def call
      rows = @rows.map do |r|
        [r.dig(:student, :name), r.dig(:student, :roll_number), r.dig(:batch, :name), r.dig(:location, :name), r[:status], r[:started_at],
         r[:submitted_at], r[:score], r[:max_score], r[:rank_overall]]
      end
      XlsxBuilder.build([{ name: @list.to_s.tr('_', ' ').capitalize, title: "#{@list.to_s.tr('_', ' ').capitalize} - #{@exam.title}",
                           headers: HEADERS, rows: rows }])
    end
  end
end
