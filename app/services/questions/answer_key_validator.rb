module Questions
  # Checks an answer key. Returns an array of human readable problems (empty when fine).
  #
  # strict: true  -> everything required for status "ready" (a complete key, options present, ...)
  # strict: false -> only internal consistency (labels inside option_count, min <= max) so drafts can be saved half done.
  #
  # options: [{ label:, body_text:, has_image: }]   has_content: whether a question image or text exists (nil = skip check)
  class AnswerKeyValidator < BaseService
    ANSWER_TYPES = %w[single multiple numerical subjective].freeze

    def initialize(answer_type:, option_mode: 'in_image', option_count: 4, correct_options: [], numeric_answer: nil, # rubocop:disable Metrics/ParameterLists
                   numeric_min: nil, numeric_max: nil, options: [], strict: true, has_content: nil)
      super()
      @answer_type = answer_type.to_s
      @option_mode = option_mode.to_s
      @option_count = option_count.to_i
      @correct = Array(correct_options).map { |o| o.to_s.upcase }
      @exact = numeric_answer
      @min = numeric_min
      @max = numeric_max
      @options = Array(options)
      @strict = strict
      @has_content = has_content
      @errors = []
    end

    def call
      return ['Answer type is not valid.'] unless ANSWER_TYPES.include?(@answer_type)

      case @answer_type
      when 'single', 'multiple' then check_choice
      when 'numerical' then check_numerical
      end
      check_content
      @errors
    end

    private

    def labels
      ('A'..'F').first(@option_count.clamp(2, 6))
    end

    def check_choice
      outside = @correct - labels
      if outside.any?
        @errors << "Correct option #{outside.join(', ')} is outside the #{@option_count} options (#{labels.first}-#{labels.last})."
      end
      @errors << 'Correct options contain duplicates.' if @correct.uniq.size != @correct.size
      check_single_count
      check_separate_options if @option_mode == 'separate'
    end

    def check_single_count # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      if @answer_type == 'single' && @correct.size > 1
        @errors << 'A single-correct question needs exactly 1 correct option.'
      elsif @strict && @answer_type == 'single' && @correct.size != 1
        @errors << 'Choose the correct option (a single-correct question needs exactly 1).'
      elsif @strict && @answer_type == 'multiple' && @correct.empty?
        @errors << 'Choose at least 1 correct option.'
      end
    end

    def check_separate_options
      given = @options.index_by { |o| o[:label].to_s.upcase }
      bad = given.keys - labels
      @errors << "Option #{bad.join(', ')} is outside the #{@option_count} options." if bad.any?
      return unless @strict

      missing = labels.reject { |l| given[l] && (given[l][:body_text].present? || given[l][:has_image]) }
      @errors << "Add text or an image for option #{missing.join(', ')}." if missing.any?
    end

    def check_numerical # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      @errors << 'Give either an exact answer or a range, not both.' if @exact && (@min || @max)
      @errors << 'A range needs both a minimum and a maximum.' if @min.nil? != @max.nil?
      @errors << 'The minimum of the range must not exceed the maximum.' if @min && @max && @min > @max
      return unless @strict && @exact.nil? && @min.nil? && @max.nil?

      @errors << 'Enter the numerical answer (an exact value, or a minimum and maximum).'
    end

    def check_content
      return unless @strict && @has_content == false

      @errors << 'Add the question image or question text.'
    end
  end
end
