module Pdf
  # One-page result PDF: student and exam details, score, rank, part-wise breakdown.
  class Scorecard < Base
    private

    def title = 'Scorecard'

    def build
      section_title('Result')
      score_summary
      breakdown_table(:parts, 'Part-wise performance')
      pdf.move_down 8
      pdf.fill_color MUTED
      pdf.text clean("Attempt status: #{@attempt.status.humanize}"), size: 9
      pdf.fill_color '000000'
    end
  end
end
