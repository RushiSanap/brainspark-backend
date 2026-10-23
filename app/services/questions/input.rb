module Questions
  # Normalises raw request attributes (strings from multipart forms or JSON) into typed values.
  # Only keys that were actually supplied are returned, so "not sent" and "sent blank" stay distinguishable.
  class Input
    TEXT_KEYS = %i[question_text solution_text model_answer].freeze
    ENUM_KEYS = %i[display_mode option_mode].freeze
    NUMERIC_KEYS = %i[numeric_answer numeric_min numeric_max].freeze
    FILE_KEYS = %i[question_image solution_image].freeze
    BATCH_PREFIX = 'batch:'.freeze

    PERMITTED = [
      :topic_id, :nature, :answer_type, :difficulty, :source, :year, :status, :display_mode, :option_mode, :option_count,
      :question_text, :solution_text, :model_answer, :numeric_answer, :numeric_min, :numeric_max, :change_note,
      :question_image, :solution_image, :remove_solution_image,
      { target_exam_ids: [], grade_ids: [], tags: [], correct_options: [], reference_images: [], remove_reference_image_ids: [],
        options: %i[label body_text image position remove_image] }
    ].freeze

    attr_reader :attrs

    def initialize(attrs)
      @attrs = (attrs.respond_to?(:to_unsafe_h) ? attrs.to_unsafe_h : attrs.to_h).with_indifferent_access
    end

    delegate :key?, to: :attrs

    def change_note = attrs[:change_note].to_s.strip.presence&.first(255)

    # ---- question-level (metadata) fields ----
    def metadata # rubocop:disable Metrics/CyclomaticComplexity
      meta = {}
      meta[:difficulty] = attrs[:difficulty].to_s if key?(:difficulty)
      meta[:source] = attrs[:source].to_s.strip.presence if key?(:source)
      meta[:year] = integer(attrs[:year], 'year') if key?(:year)
      meta[:tags] = tags if key?(:tags)
      meta[:status] = attrs[:status].to_s if key?(:status)
      meta[:target_exam_ids] = ids(:target_exam_ids) if key?(:target_exam_ids)
      meta[:grade_ids] = ids(:grade_ids) if key?(:grade_ids)
      meta
    end

    def tags
      list(attrs[:tags]).map { |t| t.squish.first(60) }.reject { |t| t.empty? || t.start_with?(BATCH_PREFIX) }.uniq
    end

    def ids(name)
      list(attrs[name]).map { |v| Integer(v, 10) }.uniq
    rescue ArgumentError, TypeError
      raise UnprocessableError, "#{name} must be a list of ids."
    end

    # ---- version-level (content / answer key) fields ----
    def content # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      c = {}
      TEXT_KEYS.each { |k| c[k] = attrs[k].to_s.strip.presence if key?(k) }
      ENUM_KEYS.each { |k| c[k] = attrs[k].to_s if key?(k) }
      c[:option_count] = integer(attrs[:option_count], 'option_count') if key?(:option_count)
      c[:correct_options] = list(attrs[:correct_options]).map(&:upcase).uniq.sort if key?(:correct_options)
      NUMERIC_KEYS.each { |k| c[k] = decimal(attrs[k], k) if key?(k) }
      c[:options] = options if key?(:options)
      files(c)
      c
    end

    def answer_type = attrs[:answer_type].to_s.presence
    def nature = attrs[:nature].to_s.presence

    def list(value)
      items = value.is_a?(String) ? value.split(/[,\s]+/) : Array(value)
      items.map { |v| v.to_s.strip }.compact_blank
    end

    private

    def files(content) # rubocop:disable Metrics/CyclomaticComplexity
      FILE_KEYS.each do |k|
        content[k] = Questions::Upload.wrap(attrs[k], field: k.to_s) if Questions::Upload.upload?(attrs[k])
      end
      refs = Array(attrs[:reference_images]).select { |f| Questions::Upload.upload?(f) }
      if refs.any?
        content[:reference_images] = refs.each_with_index.map do |f, i|
          Questions::Upload.wrap(f, field: "reference_images[#{i}]")
        end
      end
      content[:remove_reference_image_ids] = ids(:remove_reference_image_ids) if key?(:remove_reference_image_ids)
      content[:remove_solution_image] = ActiveModel::Type::Boolean.new.cast(attrs[:remove_solution_image]) if key?(:remove_solution_image)
    end

    # options may arrive as an array of hashes (JSON, or options[][label] forms) or an indexed hash (options[0][label]).
    def options
      raw = attrs[:options]
      raw = raw.sort_by { |k, _| k.to_s.to_i }.map(&:last) if raw.is_a?(Hash)
      Array(raw).each_with_index.map do |o, i|
        o = o.with_indifferent_access
        image = Questions::Upload.upload?(o[:image]) ? Questions::Upload.wrap(o[:image], field: "options[#{i}][image]") : nil
        { label: o[:label].to_s.strip.upcase, body_text: o[:body_text].to_s.strip.presence, image: image,
          position: i, remove_image: ActiveModel::Type::Boolean.new.cast(o[:remove_image]) || false }
      end
    end

    def integer(value, name)
      return nil if value.blank?

      Integer(value.to_s, 10)
    rescue ArgumentError
      raise UnprocessableError, "#{name} must be a whole number."
    end

    def decimal(value, name)
      return nil if value.to_s.strip.empty?

      number = BigDecimal(value.to_s.strip)
      raise ArgumentError unless number.finite? && number.abs < 10**13

      number
    rescue ArgumentError, TypeError
      raise UnprocessableError, "#{name} must be a number."
    end
  end
end
