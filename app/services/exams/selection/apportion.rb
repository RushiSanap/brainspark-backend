module Exams
  module Selection
    # Two-way controlled rounding: fills a rows x columns table of integers whose row sums and column sums are exactly
    # the requested totals, staying as close as possible to the proportional (ideal) table.
    # Used to split "need per chapter" by "difficulty totals" (and answer types) without losing a single question.
    class Apportion
      def self.matrix(row_totals:, col_totals:)
        new(row_totals, col_totals).matrix
      end

      def initialize(row_totals, col_totals)
        @rows = row_totals
        @cols = col_totals
        raise ArgumentError, 'row and column totals must add up to the same number' unless @rows.sum == @cols.sum
      end

      def matrix
        total = @rows.sum
        table = Array.new(@rows.size) { Array.new(@cols.size, 0) }
        return table if total.zero?

        ideal = @rows.map { |r| @cols.map { |c| Rational(r * c, total) } }
        row_left = @rows.dup
        col_left = @cols.dup
        ideal.each_with_index do |line, i|
          line.each_with_index do |value, j|
            table[i][j] = value.floor
            row_left[i] -= table[i][j]
            col_left[j] -= table[i][j]
          end
        end
        distribute_leftovers(table, ideal, row_left, col_left)
        table
      end

      private

      def distribute_leftovers(table, ideal, row_left, col_left)
        order = ideal.flat_map.with_index { |line, i| line.each_with_index.map { |v, j| [-(v - v.floor), i, j] } }.sort
        until row_left.sum.zero?
          order.each do |_frac, i, j|
            next unless row_left[i].positive? && col_left[j].positive?

            table[i][j] += 1
            row_left[i] -= 1
            col_left[j] -= 1
          end
        end
      end
    end
  end
end
