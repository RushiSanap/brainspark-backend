module Exams
  module Selection
    # Turns a normalized selection spec into rule cells with exact integer needs.
    #
    #   plan = Plan.new(spec: spec, total: 45)
    #   plan.cells.map { |c| [c.key, c.need] }
    #
    # total    - how many questions the percentages/counts are measured on (the amount to generate, or the whole part
    #            when `distribution_basis` is whole_exam)
    # existing - Candidates already in the part (only used for whole_exam: they are subtracted from each cell)
    # cap      - maximum number of questions to generate in total (after subtracting existing ones)
    class Plan
      attr_reader :cells, :warnings

      def initialize(spec:, total:, existing: [], cap: nil)
        @spec = spec
        @total = total
        @existing = existing
        @cap = cap
        @warnings = []
        @cells = build
      end

      def total_need = cells.sum(&:need)

      private

      def build
        rows = expand(@spec[:distribution], @total, [])
        rows = split(rows, :difficulty, difficulty_columns)
        rows = split(rows, :answer_type, answer_type_columns)
        cells = rows.map do |r|
          Cell.new(path: r[:path], other: r[:other], difficulty: r[:difficulty], answer_type: r[:answer_type], target: r[:need])
        end
        apply_existing(cells)
        cells
      end

      # distribution tree -> flat list of leaf rows { path:, other:, need: }
      def expand(dist, total, base_path)
        return [{ path: base_path, other: nil, need: total }] if dist.blank? || dist[:mode] == 'none' || dist[:items].blank?

        items = dist[:items]
        needs, other_need = item_needs(dist, total)
        rows = items.each_with_index.flat_map do |item, i|
          path = base_path + [{ level: dist[:level], id: item[:id] }]
          item[:children].present? ? expand(item[:children], needs[i], path) : [{ path: path, other: nil, need: needs[i] }]
        end
        rows << { path: base_path, other: { level: dist[:level], ids: items.pluck(:id) }, need: other_need } if other_need.positive?
        rows
      end

      def item_needs(dist, total)
        values = dist[:items].pluck(:value)
        if dist[:mode] == 'count'
          sum = values.sum.to_i
          if sum <= total
            [values.map(&:to_i), total - sum]
          else
            @warnings << "#{dist[:level]} counts add up to #{sum} but only #{total} are needed; scaled down"
            [LargestRemainder.call(total: total, weights: values), 0]
          end
        else
          rest = [100 - values.sum, 0].max
          shares = LargestRemainder.call(total: total, weights: values + [rest])
          [shares.first(values.size), shares.last]
        end
      end

      def difficulty_columns
        mix_columns(@spec[:difficulty_mix], Normalizer::DIFFICULTIES)
      end

      def answer_type_columns
        mix_columns(@spec.dig(:filters, :answer_type_mix), Normalizer::ANSWER_TYPES)
      end

      # [[value_or_nil, target_total]] adding up to @total, or [] when there is no mix.
      def mix_columns(mix, keys) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
        return [] if mix.blank?

        weights = keys.index_with { |k| mix[k.to_sym].to_f }.select { |_k, w| w.positive? }
        return [] if weights.empty?

        names = weights.keys
        values = weights.values
        if mix[:mode] == 'percent'
          rest = [100 - values.sum, 0].max
          shares = LargestRemainder.call(total: @total, weights: values + [rest])
        else
          sum = values.sum
          shares = scaled_counts(values, sum)
          shares << (@total - shares.sum) if sum <= @total
        end
        columns = names.each_with_index.map { |n, i| [n, shares[i]] }
        columns << [nil, shares.last] if shares.size > names.size && shares.last.positive?
        columns
      end

      def scaled_counts(values, sum)
        return values.map(&:to_i) if sum <= @total

        @warnings << "mix counts add up to #{sum.to_i} but only #{@total} are needed; scaled down"
        LargestRemainder.call(total: @total, weights: values)
      end

      def split(rows, dimension, columns)
        return rows if columns.empty?

        table = Apportion.matrix(row_totals: rows.pluck(:need), col_totals: columns.map(&:last))
        rows.each_with_index.flat_map do |row, i|
          columns.each_with_index.map { |(value, _total), j| row.merge(dimension => value, need: table[i][j]) }
        end
      end

      # whole_exam basis: subtract what the part already holds from each cell, then cap the grand total.
      def apply_existing(cells) # rubocop:disable Metrics/CyclomaticComplexity
        if @existing.any?
          assigned = Hash.new(0)
          ordered = cells.sort_by.with_index { |c, i| [c.specificity, i] }
          @existing.each do |candidate|
            cell = ordered.find { |c| c.match?(candidate) && assigned[c.key] < c.target }
            assigned[cell.key] += 1 if cell
          end
          cells.each { |c| c.need = [c.target - assigned[c.key], 0].max }
        end
        trim_to_cap(cells)
      end

      def trim_to_cap(cells)
        return unless @cap

        excess = cells.sum(&:need) - @cap
        excess.times { cells.select { |c| c.need.positive? }.max_by(&:need)&.need -= 1 }
      end
    end
  end
end
