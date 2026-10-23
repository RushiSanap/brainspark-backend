module Exports
  # Breakdown (any level) as xlsx or pdf. breakdown: the Hash returned by Analytics::ExamBreakdown.
  class QuestionAnalytics < BaseService
    COMMON = ['Attempted', 'Correct', 'Wrong', 'Partial', 'Skipped', 'Attempt rate %', 'Accuracy %', 'Avg score', 'Avg time (s)',
              'Weak'].freeze

    def initialize(exam:, breakdown:, format:)
      super()
      @exam = exam
      @breakdown = breakdown
      @format = format
      @question_level = breakdown[:level] == 'question'
    end

    def call
      title = "#{@breakdown[:level].capitalize}-wise analytics - #{@exam.title}"
      rows = @breakdown[:items].map { |i| line(i) }
      if @format == 'pdf'
        return PdfBuilder.table(title: title, subtitle: "#{@breakdown[:examinees]} examinees", headers: headers, rows: rows)
      end

      XlsxBuilder.build([{ name: "#{@breakdown[:level]}-wise", title: title, headers: headers, rows: rows }])
    end

    private

    def headers
      lead = @question_level ? %w[Q Part Chapter Topic Type] : [@breakdown[:level].capitalize, 'Group']
      tail = @question_level ? ['Difficulty index', 'Discrimination index', 'Flags', 'Option split'] : ['Questions']
      lead + COMMON + tail
    end

    def line(item)
      lead = if @question_level
               [item[:number], item[:part][:name], item[:chapter], item[:topic], item[:answer_type]]
             else
               [item[:name], item[:parent]]
             end
      common = [item[:attempted], item[:correct], item[:wrong], item[:partial], item[:skipped], item[:attempt_rate], item[:accuracy],
                item[:avg_score], item[:avg_time_seconds], item[:weak] ? 'yes' : '']
      tail = if @question_level
               [item[:difficulty_index], item[:discrimination_index], item[:flags].join(', '), option_split(item)]
             else
               [item[:question_count]]
             end
      lead + common + tail
    end

    def option_split(item)
      parts = item[:option_distribution].map { |o| "#{o[:label]}:#{o[:count]}" }
      parts = item[:numeric_distribution].map { |b| "#{b[:label]}:#{b[:count]}" } if parts.empty?
      parts.join(' ')
    end
  end
end
