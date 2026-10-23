module Exams
  module Selection
    # Raised when the bank cannot satisfy a rule and the fallback does not allow fewer questions.
    class InsufficientPool < UnprocessableError
      attr_reader :shortages

      def initialize(shortages)
        @shortages = shortages
        super(shortages.map { |s| "#{s[:label]}: need #{s[:needed]}, available #{s[:available]}" })
      end
    end
  end
end
