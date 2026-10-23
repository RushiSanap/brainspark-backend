module Exports
  # Batch dashboard as xlsx: one sheet with the exams, one with the chapter accuracy. report: Analytics::BatchReport hash.
  class BatchReport < BaseService
    EXAM_HEADERS = ['Exam', 'Date', 'Assigned', 'Attempted', 'Participation %', 'Participants', 'Average score', 'Highest', 'Max score',
                    'Average score %'].freeze
    CHAPTER_HEADERS = %w[Chapter Section Subject Attempted Correct Accuracy%].freeze

    def initialize(report:)
      super()
      @report = report
    end

    def call
      batch = @report[:batch]
      exams = @report[:exams].map do |e|
        [e[:title], e[:date], e[:assigned], e[:attempted], e[:participation_rate], e[:participants], e[:avg_score], e[:highest],
         e[:max_score], e[:avg_score_pct]]
      end
      by_chapter = @report[:heatmap][:cells].index_by { |c| c[:chapter_id] }
      chapters = @report[:heatmap][:chapters].map do |c|
        cell = by_chapter[c[:id]] || {}
        [c[:name], c[:section], c[:subject], cell[:attempted], cell[:correct], cell[:accuracy]]
      end
      XlsxBuilder.build([
                          { name: 'Exams', title: "Batch report - #{batch[:name]} (#{batch[:location][:name]})", headers: EXAM_HEADERS,
                            rows: exams },
                          { name: 'Chapters', headers: CHAPTER_HEADERS, rows: chapters }
                        ])
    end
  end
end
