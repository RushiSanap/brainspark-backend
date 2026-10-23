module Attempts
  # Part-wise timing: each ExamPart has its own duration; part N unlocks when part N-1's time is over.
  # Offsets are measured in "active" seconds (pauses excluded). Extra time (profile %, compensatory, grants) scales every
  # part by (base + extra) / base; the last part always runs until the overall end of the attempt.
  class PartTiming
    Part = Struct.new(:part, :status, :remaining_seconds, :limit_seconds, keyword_init: true)

    def initialize(attempt, clock)
      @attempt = attempt
      @clock = clock
      @exam = attempt.exam
    end

    def enabled? = @exam.part_wise_timing

    def parts
      @parts ||= build
    end

    def status_for(part_id)
      return 'open' unless enabled?

      parts.find { |p| p.part.id == part_id }&.status || 'open'
    end

    def active_part
      parts.find { |p| p.status == 'active' }
    end

    private

    def build
      list = @exam.parts.to_a
      return list.map { |p| Part.new(part: p, status: 'open', remaining_seconds: nil, limit_seconds: nil) } unless enabled?

      elapsed = @clock.elapsed_active_seconds
      overall = @clock.remaining_seconds
      factor = scale_factor
      start = 0.0
      list.each_with_index.map do |part, idx|
        limit = part.duration_minutes.to_i.positive? ? part.duration_minutes * 60 * factor : nil
        last = idx == list.size - 1
        finish = limit && !last ? start + limit : Float::INFINITY
        entry = entry_for(part, start, finish, elapsed, overall, limit)
        start = finish
        entry
      end
    end

    def entry_for(part, start, finish, elapsed, overall, limit) # rubocop:disable Metrics/ParameterLists
      if elapsed < start
        Part.new(part: part, status: 'locked', remaining_seconds: limit&.round, limit_seconds: limit&.round)
      elsif elapsed >= finish
        Part.new(part: part, status: 'over', remaining_seconds: 0, limit_seconds: limit&.round)
      else
        left = finish.finite? ? [(finish - elapsed).ceil, overall].min : overall
        Part.new(part: part, status: 'active', remaining_seconds: left, limit_seconds: limit&.round)
      end
    end

    def scale_factor
      base = @attempt.base_duration_seconds
      return 1.0 unless base.positive?

      (base + @attempt.extra_seconds).to_f / base
    end
  end
end
