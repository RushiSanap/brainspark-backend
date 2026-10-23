module Ocr
  # Splits OCR text into the question stem and detected options (A/B/C/D, "(A)", "A.", "A)", "(1)").
  # Conservative: options are only reported when they form an ascending run starting at A (or 1) of at least two.
  class Parser < BaseService
    Result = Struct.new(:stem, :options, keyword_init: true)
    Option = Struct.new(:label, :text, keyword_init: true) do
      def to_h = { label: label, body_text: text }
    end

    # (A) | (a) | (1)  or  A. A) A: a) 1)   -- a bare "1." / "a." is NOT an option marker (question numbers, list items)
    MARKER = /
      (?<![[:alnum:]])
      (?:
        \((?<paren>[A-Fa-f1-6])\)
        | (?<dot>[A-F])[.:)]
        | (?<close>[a-f1-6])\)
      )
      (?=\s|\z)
    /x
    LABELS = %w[A B C D E F].freeze

    def initialize(text)
      super()
      @text = text.to_s.gsub("\r\n", "\n").strip
    end

    def call
      markers = find_markers
      run = best_run(markers)
      return Result.new(stem: strip_number(collapse_stem(@text)), options: []) if run.size < 2

      options = run.each_with_index.map do |marker, i|
        finish = run[i + 1]&.fetch(:start) || @text.length
        Option.new(label: marker[:label], text: collapse(@text[marker[:finish]...finish]))
      end
      Result.new(stem: strip_number(collapse_stem(@text[0...run.first[:start]])), options: options)
    end

    private

    def find_markers
      @text.to_enum(:scan, MARKER).map do
        m = Regexp.last_match
        raw = m[:paren] || m[:dot] || m[:close]
        { label: normalize(raw), start: m.begin(0), finish: m.end(0) }
      end
    end

    def normalize(raw)
      raw.match?(/\d/) ? LABELS[raw.to_i - 1] : raw.upcase
    end

    # The last ascending run A, B, C... (options come after the stem).
    def best_run(markers)
      best = []
      markers.each_index do |i|
        next unless markers[i][:label] == 'A'

        run = [markers[i]]
        markers[(i + 1)..].each do |m|
          break if m[:label] != LABELS[run.size]

          run << m
        end
        best = run if run.size >= 2 && run.size >= best.size
      end
      best
    end

    def collapse(str)
      str.to_s.gsub(/\s*\n\s*/, ' ').squeeze(' ').strip
    end

    def collapse_stem(str)
      str.to_s.gsub(/[ \t]+/, ' ').gsub(/ ?\n ?/, "\n").strip
    end

    def strip_number(stem)
      stem.sub(/\A\s*(?:Q(?:uestion)?\.?\s*)?\d{1,3}\s*[.):]\s+/i, '')
    end
  end
end
