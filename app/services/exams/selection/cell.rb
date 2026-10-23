module Exams
  module Selection
    # One "rule cell": a slice of the bank (leaf of the distribution tree x difficulty x answer type) with a number of
    # questions needed from it. `key` is stored on generated exam questions as `rule_key` (e.g. "chapter:12|hard").
    class Cell
      NEIGHBOURS = { 'easy' => %w[medium hard], 'medium' => %w[easy hard], 'hard' => %w[medium easy] }.freeze

      attr_accessor :need
      attr_reader :path, :other, :difficulty, :answer_type, :target

      # path: [{level:, id:}] the item chain; other: {level:, ids:} when this is the "everything else" slice.
      def initialize(path:, other:, difficulty:, answer_type:, target:)
        @path = path
        @other = other
        @difficulty = difficulty
        @answer_type = answer_type
        @target = target
        @need = target
      end

      def leaf
        path.last
      end

      def key
        base = leaf ? "#{leaf[:level]}:#{leaf[:id]}" : 'scope'
        base += "~other_#{other[:level]}" if other
        [base, difficulty, answer_type].compact.join('|')
      end

      def specificity
        (difficulty.nil? ? 1 : 0) + (answer_type.nil? ? 1 : 0)
      end

      def match?(candidate)
        leaf_match?(candidate) && (difficulty.nil? || candidate.difficulty == difficulty)
      end

      # Everything except the difficulty (used by the neighbour-difficulty fallback).
      def leaf_match?(candidate)
        path.all? { |p| candidate.public_send(:"#{p[:level]}_id") == p[:id] } &&
          (other.nil? || other[:ids].exclude?(candidate.public_send(:"#{other[:level]}_id"))) &&
          (answer_type.nil? || candidate.answer_type == answer_type)
      end

      def neighbours
        difficulty ? NEIGHBOURS.fetch(difficulty) : []
      end

      def label(taxonomy)
        parts = path.map { |p| taxonomy.name(p[:level], p[:id]) }
        parts << 'Rest of scope' if parts.empty? && other.nil?
        parts << "Other #{other[:level]}s" if other
        parts << difficulty.capitalize if difficulty
        parts << answer_type if answer_type
        parts.join(' / ')
      end

      def to_h(taxonomy = nil)
        {
          key: key, label: taxonomy ? label(taxonomy) : key,
          level: leaf&.dig(:level), id: leaf&.dig(:id), other: other,
          difficulty: difficulty, answer_type: answer_type, target: target, needed: need
        }
      end
    end
  end
end
