module Exams
  module Selection
    # POST /exams/:id/selection/pool_preview - "need vs available" for every rule cell, nothing is picked or saved.
    # `picked` is what a generate with the requested fallback would manage; `shortfall` is what would still be missing.
    class PoolPreview < BaseService
      def initialize(exam:, user:, selections:, keep_existing_random: false, rng: Random.new)
        super()
        @exam = exam
        @access = Access.new(user)
        @selections = selections
        @keep_random = keep_existing_random
        @rng = rng
      end

      def call
        @access.authorize!(@exam)
        results = Runner.new(exam: @exam, access: @access, specs: @selections, persist: false, strict: false,
                             keep_existing_random: @keep_random, rng: @rng).call
        results.map { |r| format_part(r) }
      end

      private

      def format_part(res) # rubocop:disable Metrics/AbcSize
        picked = res.result.picks.group_by { |p| p.cell.key }.transform_values(&:size)
        fallback_used = res.result.picks.count { |p| p.via == :fallback }
        cells = res.plan.cells.map do |cell|
          got = picked.fetch(cell.key, 0)
          cell.to_h(res.taxonomy).merge(available: res.result.available[cell.key], picked: got, shortfall: [cell.need - got, 0].max)
        end
        {
          part_id: res.part.id, part_name: res.part.name, count: res.spec[:count], existing_in_part: res.existing_count,
          to_generate: res.to_generate, distribution_basis: res.spec[:distribution_basis], fallback: res.spec[:fallback],
          cells: cells, total_needed: cells.sum { |c| c[:needed] }, pool_size: res.pool_size,
          fallback_filled: fallback_used, shortages: res.result.shortages, feasible: res.result.shortages.empty?,
          warnings: res.plan.warnings
        }
      end
    end
  end
end
