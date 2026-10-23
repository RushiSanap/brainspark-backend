module Exams
  module Selection
    # Splits an integer `total` across `weights` so the parts add up exactly (largest remainder / Hamilton method).
    #   Exams::Selection::LargestRemainder.call(total: 45, weights: [40, 35, 25]) # => [18, 16, 11]
    # The leftover units go to the largest fractional parts; ties go to the earlier item.
    class LargestRemainder < BaseService
      def initialize(total:, weights:)
        super()
        @total = total.to_i
        @weights = weights.map { |w| Rational(w.to_s) }
      end

      def call # rubocop:disable Metrics/CyclomaticComplexity
        sum = @weights.sum
        return Array.new(@weights.size, 0) unless sum.positive? && @total.positive?

        quotas = @weights.map { |w| @total * w / sum }
        shares = quotas.map(&:floor)
        leftover = @total - shares.sum
        ranked = quotas.each_with_index.sort_by { |q, i| [-(q - q.floor), i] }.map(&:last)
        ranked.first(leftover).each { |i| shares[i] += 1 }
        shares
      end
    end
  end
end
