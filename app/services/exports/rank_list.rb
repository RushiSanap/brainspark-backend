module Exports
  # Rank list as xlsx or pdf. rows: AnalyticsRankRowSerializer hashes.
  class RankList < BaseService
    HEADERS = ['Rank', 'Rank (location)', 'Rank (batch)', 'Student', 'Roll no.', 'Batch', 'Location', 'Score', 'Max score', 'Score %',
               'Percentile', 'Accuracy %', 'Correct', 'Wrong', 'Unattempted', 'Time (min)', 'Status'].freeze

    def initialize(exam:, rows:, format:)
      super()
      @exam = exam
      @rows = rows
      @format = format
    end

    def call
      table = @rows.map { |r| line(r) }
      if @format == 'pdf'
        return PdfBuilder.table(title: "Rank list - #{@exam.title}", subtitle: "#{@rows.size} students", headers: HEADERS,
                                rows: table)
      end

      XlsxBuilder.build([{ name: 'Rank list', title: "Rank list - #{@exam.title}", headers: HEADERS, rows: table }])
    end

    private

    def line(row)
      student = row[:student]
      minutes = row[:time_taken_seconds] && (row[:time_taken_seconds] / 60.0).round(1)
      [row[:rank_overall], row[:rank_location], row[:rank_batch], student[:name], student[:roll_number], row.dig(:batch, :name),
       row.dig(:location, :name), row[:score], row[:max_score], row[:score_pct], row[:percentile], row[:accuracy],
       row[:correct_count], row[:wrong_count], row[:unattempted_count], minutes, row[:attempt_status]]
    end
  end
end
