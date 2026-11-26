module Attempts
  # Part-wise timing: each timing block has one duration (its first part's); the block after it unlocks when that time is over.
  # A part that shares its timer with the part above is in the same block, so it has that block's status and clock.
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

    def build # rubocop:disable Metrics/CyclomaticComplexity
      list = @exam.parts.to_a
      return list.map { |p| Part.new(part: p, status: 'open', remaining_seconds: nil, limit_seconds: nil) } unless enabled?

      elapsed = @clock.elapsed_active_seconds
      overall = @clock.remaining_seconds
      factor = scale_factor
      blocks = ExamPart.timing_blocks(list)
      start = 0.0
      blocks.each_with_index.flat_map do |block, idx|
        head = block.first
        limit = head.duration_minutes.to_i.positive? ? head.duration_minutes * 60 * factor : nil
        last = idx == blocks.size - 1
        finish = limit && !last ? start + limit : Float::INFINITY
        entry = entry_for(head, start, finish, elapsed, overall, limit)
        start = finish
        # every part of a shared block has the block's status and clock
        block.map do |part|
          Part.new(part: part, status: entry.status, remaining_seconds: entry.remaining_seconds, limit_seconds: entry.limit_seconds)
        end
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
