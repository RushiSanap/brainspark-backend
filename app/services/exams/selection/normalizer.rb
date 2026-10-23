module Exams
  module Selection
    # Validates one raw `selection` hash (see docs/api/exams.md) and returns it with defaults filled in and symbol keys.
    # Raises UnprocessableError listing every problem found.
    class Normalizer < BaseService
      DIFFICULTIES = %w[easy medium hard].freeze
      ANSWER_TYPES = %w[single multiple numerical].freeze
      FALLBACKS = %w[none neighbour_difficulty same_chapter accept_fewer].freeze
      BASES = %w[gap whole_exam].freeze
      MODES = %w[count percent none].freeze
      DISTRIBUTION_LEVELS = %w[section chapter topic].freeze

      # default_scope: { level:, ids: } used when the request has no scope (e.g. the subject of a single-subject part).
      def initialize(raw, default_scope: nil)
        super()
        @raw = deep_symbolize(raw)
        @raw[:scope] = default_scope if @raw[:scope].blank? && default_scope
        @errors = []
      end

      def call # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
        spec = {
          part_id: int(@raw[:part_id]),
          count: @raw[:count].presence && int(@raw[:count]),
          scope: scope(@raw[:scope]),
          distribution: distribution(@raw[:distribution], scope_level: @raw.dig(:scope, :level), path: 'distribution'),
          distribution_basis: choice(@raw[:distribution_basis].presence || 'gap', BASES, 'distribution_basis'),
          difficulty_mix: difficulty_mix(@raw[:difficulty_mix]),
          filters: filters(@raw[:filters] || {}),
          fallback: choice(@raw[:fallback].presence || 'none', FALLBACKS, 'fallback')
        }
        @errors << 'part_id is required' unless spec[:part_id]
        @errors << 'count must be a positive whole number' if spec[:count] && spec[:count] < 1
        raise UnprocessableError, @errors if @errors.any?

        spec
      end

      private

      def deep_symbolize(raw)
        raw = raw.to_unsafe_h if raw.respond_to?(:to_unsafe_h)
        (raw || {}).deep_symbolize_keys
      end

      def int(value)
        return nil if value.blank?

        Integer(value.to_s, 10)
      rescue ArgumentError
        @errors << "#{value.inspect} is not a whole number"
        nil
      end

      def num(value, label)
        Float(value.to_s).then { |f| (f % 1).zero? ? f.to_i : f }
      rescue ArgumentError, TypeError
        @errors << "#{label} must be a number"
        nil
      end

      def choice(value, allowed, label)
        value = value.to_s
        @errors << "#{label} must be one of #{allowed.join(', ')}" unless allowed.include?(value)
        value
      end

      def ids(value)
        Array(value).filter_map { |v| int(v) }.uniq
      end

      def scope(raw)
        raw ||= {}
        level = raw[:level].to_s
        @errors << "scope.level must be one of #{Taxonomy::LEVELS.join(', ')}" unless Taxonomy::LEVELS.include?(level)
        list = ids(raw[:ids])
        @errors << 'scope.ids must not be empty' if list.empty?
        { level: level, ids: list }
      end

      def distribution(raw, scope_level:, path:)
        return { mode: 'none', items: [] } if raw.blank?

        mode = choice(raw[:mode].presence || 'none', MODES, "#{path}.mode")
        return { mode: 'none', items: [] } if mode == 'none'

        level = raw[:level].to_s
        check_level(level, scope_level, path)
        items = Array(raw[:items]).each_with_index.map { |item, i| distribution_item(item, mode, level, "#{path}.items[#{i}]") }
        check_items(items, mode, path)
        { level: level, mode: mode, items: items }
      end

      def check_level(level, parent_level, path)
        unless DISTRIBUTION_LEVELS.include?(level)
          @errors << "#{path}.level must be one of #{DISTRIBUTION_LEVELS.join(', ')}"
          return
        end
        parent = Taxonomy.level_index(parent_level)
        @errors << "#{path}.level must be below #{parent_level}" if parent && Taxonomy.level_index(level) <= parent
      end

      def distribution_item(item, mode, level, path) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
        item ||= {}
        value = num(item[:value], "#{path}.value")
        if value
          @errors << "#{path}.value must not be negative" if value.negative?
          @errors << "#{path}.value must be a whole number" if mode == 'count' && !value.is_a?(Integer)
        end
        entry = { id: int(item[:id]), value: value }
        @errors << "#{path}.id is required" unless entry[:id]
        children = item[:children] || item[:distribution]
        entry[:children] = distribution(children, scope_level: level, path: "#{path}.children") if children.present?
        entry
      end

      def check_items(items, mode, path)
        @errors << "#{path}.items must not be empty" if items.empty?
        item_ids = items.pluck(:id)
        @errors << "#{path}.items contains the same id twice" if item_ids.uniq.size != item_ids.size
        return unless mode == 'percent'

        total = items.sum { |i| i[:value].to_f }
        @errors << "#{path}: percentages add up to #{total.round(2)}, which is more than 100" if total > 100.0001
      end

      def difficulty_mix(raw) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
        return nil if raw.blank?

        mode = choice(raw[:mode].presence || 'count', %w[count percent], 'difficulty_mix.mode')
        mix = { mode: mode }
        DIFFICULTIES.each do |d|
          mix[d.to_sym] = raw[d.to_sym].nil? ? 0 : num(raw[d.to_sym], "difficulty_mix.#{d}")
          @errors << "difficulty_mix.#{d} must not be negative" if mix[d.to_sym]&.negative?
        end
        total = DIFFICULTIES.sum { |d| mix[d.to_sym].to_f }
        @errors << 'difficulty_mix percentages add up to more than 100' if mode == 'percent' && total > 100.0001
        total.zero? ? nil : mix
      end

      def answer_type_mix(raw) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
        return nil if raw.blank?

        mode = choice(raw[:mode].presence || 'count', %w[count percent], 'filters.answer_type_mix.mode')
        mix = { mode: mode }
        ANSWER_TYPES.each do |t|
          mix[t.to_sym] = raw[t.to_sym].nil? ? 0 : num(raw[t.to_sym], "filters.answer_type_mix.#{t}")
        end
        unknown = raw.keys - ANSWER_TYPES.map(&:to_sym) - [:mode]
        @errors << "filters.answer_type_mix has unknown keys: #{unknown.join(', ')}" if unknown.any?
        ANSWER_TYPES.sum { |t| mix[t.to_sym].to_f }.zero? ? nil : mix
      end

      def filters(raw)
        {
          target_exam_ids: ids(raw[:target_exam_ids]),
          answer_type_mix: answer_type_mix(raw[:answer_type_mix]),
          sources: Array(raw[:sources]).map(&:to_s).compact_blank,
          tags: Array(raw[:tags]).map(&:to_s).compact_blank,
          exclude_tags: Array(raw[:exclude_tags]).map(&:to_s).compact_blank,
          grade_ids: ids(raw[:grade_ids]),
          exclude_recently_used: recently_used(raw[:exclude_recently_used]),
          exclude_question_ids: ids(raw[:exclude_question_ids]),
          prefer_least_used: ActiveModel::Type::Boolean.new.cast(raw[:prefer_least_used]) || false
        }
      end

      def recently_used(raw)
        return nil if raw.blank?

        days = int(raw[:days])
        exams = int(raw[:exams])
        return nil unless days || exams

        { days: days, exams: exams, batch_ids: ids(raw[:batch_ids]) }
      end
    end
  end
end
