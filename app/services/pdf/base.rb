require 'prawn'
require 'prawn/table'

module Pdf
  # Shared helpers for the student PDFs. Built with prawn primitives only (no external assets); text is limited to the
  # built-in fonts' character set, so it is transliterated defensively.
  #   Pdf::Scorecard.call(student:, exam:, attempt:, result:) -> binary PDF String
  class Base < BaseService
    BRAND = '1F4E79'.freeze
    MUTED = '666666'.freeze
    BAR = '2E86C1'.freeze
    GOOD = '2E8B57'.freeze
    BAD = 'C0392B'.freeze

    def initialize(student:, exam:, attempt:, result:) # rubocop:disable Lint/MissingSuper
      @student = student
      @exam = exam
      @attempt = attempt
      @result = result
      @visibility = Results::Visibility.new(exam)
    end

    def call
      pdf = Prawn::Document.new(page_size: 'A4', margin: 40, info: { Title: title, Author: 'BrainSpark' })
      @pdf = pdf
      header
      build
      footer
      pdf.render
    end

    private

    attr_reader :pdf

    def title = raise(NotImplementedError)
    def build = raise(NotImplementedError)

    def clean(text)
      text.to_s.encode('Windows-1252', invalid: :replace, undef: :replace, replace: '?').encode('UTF-8')
    end

    def header
      pdf.fill_color BRAND
      pdf.text 'BrainSpark', size: 22, style: :bold
      pdf.fill_color '000000'
      pdf.text clean(title), size: 14, style: :bold
      pdf.move_down 4
      pdf.fill_color MUTED
      pdf.text clean("#{@exam.title}  |  #{@exam.window_start_at.strftime('%d %b %Y') if @exam.window_start_at}"), size: 10
      pdf.fill_color '000000'
      pdf.stroke_horizontal_rule
      pdf.move_down 10
      student_block
    end

    def student_block
      profile = @student.student_profile
      batch = profile&.batch
      location = batch ? batch.course.location.name : nil
      rows = [['Student', clean(@student.name), 'Roll number', clean(profile&.roll_number || '-')],
              ['Batch', clean(batch&.name || '-'), 'Location', clean(location || '-')]]
      pdf.table(rows, width: pdf.bounds.width, cell_style: { size: 10, borders: [] }) do
        column(0).font_style = :bold
        column(2).font_style = :bold
      end
      pdf.move_down 10
    end

    def footer
      pdf.number_pages 'Page <page> of <total>', at: [pdf.bounds.right - 100, -10], width: 100, align: :right, size: 8
      pdf.repeat(:all) do
        pdf.fill_color MUTED
        pdf.draw_text "Generated #{Time.current.strftime('%d %b %Y %H:%M')} IST - BrainSpark", at: [0, -10], size: 8
        pdf.fill_color '000000'
      end
    end

    def section_title(text)
      pdf.move_down 8
      pdf.fill_color BRAND
      pdf.text clean(text), size: 12, style: :bold
      pdf.fill_color '000000'
      pdf.move_down 4
    end

    def score_summary
      score = @result.score.to_f
      max = @result.max_score.to_f
      pct = max.zero? ? '-' : format('%.1f%%', score * 100 / max)
      rows = [['Score', outof(score, max), 'Percentage', pct],
              ['Accuracy', @result.accuracy ? format('%.1f%%', @result.accuracy) : '-', 'Time taken', duration(@result.time_taken_seconds)],
              ['Correct', @result.correct_count, 'Wrong', @result.wrong_count],
              ['Partial', @result.partial_count, 'Unattempted', @result.unattempted_count]]
      rows.concat(rank_rows) if @visibility.rank?
      pdf.table(rows, width: pdf.bounds.width, cell_style: { size: 10, padding: 5 }) do
        column(0).font_style = :bold
        column(2).font_style = :bold
      end
    end

    def rank_rows
      [['Rank (overall)', @result.rank_overall || '-', 'Percentile', @result.percentile ? format('%.2f', @result.percentile) : '-'],
       ['Rank (location)', @result.rank_location || '-', 'Rank (batch)', @result.rank_batch || '-']]
    end

    def outof(score, max) = "#{format('%g', score)} / #{format('%g', max)}"

    def pad(number) = number.to_s.rjust(2, '0')

    def duration(seconds)
      return '-' unless seconds

      "#{seconds / 3600}h #{pad((seconds % 3600) / 60)}m #{pad(seconds % 60)}s"
    end

    def breakdown(key) = Array(@result.breakdown[key.to_s])

    def breakdown_table(key, label)
      entries = breakdown(key)
      return if entries.empty?

      section_title(label)
      rows = [[label.split.first, 'Correct', 'Wrong', 'Skipped', 'Score', 'Accuracy']] +
             entries.map do |e|
               [clean(e['name']), e['correct'], e['wrong'], e['unattempted'], outof(e['score'], e['max_score']), accuracy(e)]
             end
      pdf.table(rows, header: true, width: pdf.bounds.width, cell_style: { size: 9, padding: 4 }) do
        row(0).font_style = :bold
        row(0).background_color = 'E8EEF4'
      end
    end

    def accuracy(entry)
      entry['accuracy'] ? format('%.0f%%', entry['accuracy']) : '-'
    end
  end
end
