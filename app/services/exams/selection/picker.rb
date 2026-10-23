module Exams
  module Selection
    # Picks questions for every cell of a plan, in memory.
    #   1. each cell takes `need` random matches (most specific cells first, so "any difficulty" cells only get leftovers)
    #   2. cells that are still short use the fallback: neighbour_difficulty (same slice, nearest difficulty first),
    #      same_chapter (also widens a topic slice to its chapter). `none` / `accept_fewer` do not fill.
    class Picker
      Pick = Struct.new(:candidate, :cell, :via)
      Result = Struct.new(:picks, :shortages, :available, keyword_init: true)

      def initialize(plan:, candidates:, fallback:, rng: Random.new, prefer_least_used: false, previous_ids: [], taxonomy: Taxonomy.new) # rubocop:disable Metrics/ParameterLists
        @plan = plan
        @candidates = candidates
        @fallback = fallback
        @rng = rng
        @prefer_least_used = prefer_least_used
        @previous_ids = previous_ids
        @taxonomy = taxonomy
      end

      # Random order; previously used (regenerate) go last; optionally least-used first.
      def self.order(candidates, rng: Random.new, prefer_least_used: false, previous_ids: [])
        previous = previous_ids.to_set
        candidates.shuffle(random: rng).each_with_index.sort_by do |c, i|
          [previous.include?(c.id) ? 1 : 0, prefer_least_used ? c.usage_count.to_i : 0, i]
        end.map(&:first)
      end

      def call # rubocop:disable Metrics/CyclomaticComplexity
        ordered = self.class.order(@candidates, rng: @rng, prefer_least_used: @prefer_least_used, previous_ids: @previous_ids)
        @taken = Set.new
        @got = Hash.new(0)
        @picks = []
        available = @plan.cells.to_h { |cell| [cell.key, ordered.count { |c| cell.match?(c) }] }
        cells = @plan.cells.select { |c| c.need.positive? }
        cells.sort_by.with_index { |c, i| [c.specificity, i] }.each { |cell| take(cell, ordered, :primary) { |c| cell.match?(c) } }
        fill_shortages(cells, ordered) if %w[neighbour_difficulty same_chapter].include?(@fallback)
        Result.new(picks: @picks, shortages: shortages(cells, available), available: available)
      end

      private

      def take(cell, ordered, via)
        ordered.each do |c|
          break if @got[cell.key] >= cell.need
          next if @taken.include?(c.id) || !yield(c)

          @taken << c.id
          @got[cell.key] += 1
          @picks << Pick.new(c, cell, via)
        end
      end

      def fill_shortages(cells, ordered)
        cells.each do |cell|
          tiers(cell).each do |predicate|
            break if @got[cell.key] >= cell.need

            take(cell, ordered, :fallback, &predicate)
          end
        end
      end

      def tiers(cell) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
        tiers = cell.neighbours.map { |d| ->(c) { cell.leaf_match?(c) && c.difficulty == d } }
        return tiers unless @fallback == 'same_chapter' && cell.leaf && cell.leaf[:level] == 'topic'

        chapter_id = @taxonomy.chapter_of('topic', cell.leaf[:id])
        in_chapter = ->(c) { c.chapter_id == chapter_id && (cell.answer_type.nil? || c.answer_type == cell.answer_type) }
        order = [cell.difficulty, *cell.neighbours].compact
        tiers + order.map { |d| ->(c) { in_chapter.call(c) && c.difficulty == d } } + [in_chapter]
      end

      def shortages(cells, available)
        cells.filter_map do |cell|
          missing = cell.need - @got[cell.key]
          next unless missing.positive?

          { key: cell.key, label: cell.label(@taxonomy), needed: cell.need, available: available[cell.key], picked: @got[cell.key],
            missing: missing }
        end
      end
    end
  end
end
