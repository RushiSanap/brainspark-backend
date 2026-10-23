module Exams
  module Selection
    # GET /exams/:id/selection/summary - what the paper holds now versus what the stored rules asked for, per part, section,
    # chapter, topic and difficulty (the "summary panel" of the review step).
    class Summary < BaseService
      LEVELS = %w[section chapter topic].freeze

      def initialize(exam:)
        super()
        @exam = exam
        @taxonomy = Taxonomy.new
      end

      def call
        rules = @exam.selection_rules.index_by(&:exam_part_id)
        parts = @exam.parts.map { |part| part_summary(part, rules[part.id]) }
        { parts: parts, selected_total: parts.sum { |p| p[:selected_count] }, target_total: @exam.total_questions }
      end

      private

      def part_summary(part, rule) # rubocop:disable Metrics/CyclomaticComplexity
        eqs = part.exam_questions.to_a
        candidates = Candidate.from_scope(Question.where(id: eqs.map(&:question_id)))
        plan = rule && build_plan(rule, part)
        {
          part_id: part.id, name: part.name, target_count: part.question_count, selected_count: eqs.size,
          manual_count: eqs.count { |e| e.source == 'manual' }, random_count: eqs.count { |e| e.source == 'random' },
          rule: rule && { count: plan.spec_count, fallback: rule.config['fallback'],
                          distribution_basis: rule.config['distribution_basis'] },
          by_difficulty: difficulty_rows(candidates, plan),
          by_section: level_rows('section', candidates, plan), by_chapter: level_rows('chapter', candidates, plan),
          by_topic: level_rows('topic', candidates, plan),
          cells: plan ? cell_rows(candidates, plan) : [],
          warnings: plan ? plan.warnings : []
        }
      end

      PlanView = Struct.new(:plan, :spec_count) do
        delegate :cells, :warnings, to: :plan
      end

      def build_plan(rule, part)
        spec = Normalizer.call(rule.config.merge('part_id' => part.id))
        count = spec[:count] || part.question_count
        PlanView.new(Plan.new(spec: spec, total: count), count)
      rescue UnprocessableError
        nil
      end

      def difficulty_rows(candidates, plan) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
        Normalizer::DIFFICULTIES.map do |d|
          target = plan&.cells&.select { |c| c.difficulty == d }&.sum(&:target)
          { difficulty: d, selected: candidates.count { |c| c.difficulty == d }, target: plan && target.positive? ? target : nil }
        end
      end

      def level_rows(level, candidates, plan)
        selected = candidates.group_by { |c| c.public_send(:"#{level}_id") }.transform_values(&:size)
        targets = plan ? level_targets(level, plan) : {}
        (selected.keys | targets.keys).compact.map do |id|
          { id: id, name: @taxonomy.name(level, id), selected: selected.fetch(id, 0), target: targets[id] }
        end.sort_by { |r| r[:name] } # rubocop:disable Style/MultilineBlockChain
      end

      # Rolls the leaf-cell targets up to `level` (a chapter target also counts toward its section).
      def level_targets(level, plan)
        plan.cells.each_with_object(Hash.new(0)) do |cell, totals|
          leaf = cell.leaf or next
          chain = @taxonomy.ancestors(leaf[:level], leaf[:id])
          id = chain[level]
          totals[id] += cell.target if id && Taxonomy.level_index(leaf[:level]) >= Taxonomy.level_index(level)
        end
      end

      def cell_status(selected, target)
        return 'ok' if selected == target

        selected < target ? 'short' : 'over'
      end

      def cell_rows(candidates, plan) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
        ordered = plan.cells.sort_by.with_index { |c, i| [c.specificity, i] }
        assigned = Hash.new(0)
        candidates.each do |cand|
          cell = ordered.find { |c| c.match?(cand) && assigned[c.key] < c.target } || ordered.find { |c| c.match?(cand) }
          assigned[cell.key] += 1 if cell
        end
        plan.cells.map do |cell|
          sel = assigned[cell.key]
          base = cell.to_h(@taxonomy).slice(:key, :label, :difficulty, :answer_type, :target)
          base.merge(selected: sel, status: cell_status(sel, cell.target))
        end
      end
    end
  end
end
