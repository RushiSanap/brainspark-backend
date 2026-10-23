module Pdf
  # Result summary: the scorecard plus drawn bar charts for sections, chapters and topics, and weak areas.
  class Summary < Base
    WEAK_BELOW = 50.0
    CHART_LABEL_WIDTH = 150
    BAR_HEIGHT = 10
    ROW_HEIGHT = 16

    private

    def title = 'Result summary'

    def build
      section_title('Result')
      score_summary
      breakdown_table(:parts, 'Part-wise performance')
      bar_chart(:sections, 'Section-wise accuracy')
      bar_chart(:chapters, 'Chapter-wise accuracy')
      bar_chart(:topics, 'Topic-wise accuracy')
      weak_areas
    end

    # Horizontal bars: width = accuracy % (0..100); green >= 50, red below; value printed at the right.
    def bar_chart(key, label)
      entries = breakdown(key).reject { |e| e['accuracy'].nil? }
      return if entries.empty?

      section_title(label)
      track = pdf.bounds.width - CHART_LABEL_WIDTH - 40
      entries.each do |entry|
        pdf.start_new_page if pdf.cursor < ROW_HEIGHT + 10
        draw_bar(entry, track)
      end
    end

    def draw_bar(entry, track)
      top = pdf.cursor
      pdf.text_box clean(entry['name']).truncate(32), at: [0, top], width: CHART_LABEL_WIDTH - 6, height: ROW_HEIGHT, size: 8,
                                                      overflow: :truncate
      accuracy = entry['accuracy'].to_f.clamp(0, 100)
      pdf.fill_color 'EEEEEE'
      pdf.fill_rectangle [CHART_LABEL_WIDTH, top - 2], track, BAR_HEIGHT
      pdf.fill_color accuracy >= WEAK_BELOW ? GOOD : BAD
      pdf.fill_rectangle [CHART_LABEL_WIDTH, top - 2], track * accuracy / 100.0, BAR_HEIGHT
      pdf.fill_color '000000'
      pdf.draw_text format('%.0f%%', accuracy), at: [CHART_LABEL_WIDTH + track + 6, top - 10], size: 8
      pdf.move_down ROW_HEIGHT
    end

    def weak_areas
      weak = breakdown(:topics).select { |e| e['accuracy'] && e['accuracy'] < WEAK_BELOW }.sort_by { |e| e['accuracy'] }
      section_title('Weak areas to revise')
      if weak.empty?
        pdf.text 'No weak topics in this exam. Keep it up!', size: 10
        return
      end
      weak.first(10).each do |e|
        attempted = e['correct'].to_i + e['wrong'].to_i + e['partial'].to_i
        pdf.text clean("#{e['name']} - #{format('%.0f', e['accuracy'])}% accuracy (#{e['correct']} of #{attempted} correct)"), size: 10
      end
    end
  end
end
