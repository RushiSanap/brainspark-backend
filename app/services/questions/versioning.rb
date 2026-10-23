module Questions
  # Creates QuestionVersion rows. A new version starts as a copy of `base` (when given), applies the supplied
  # content changes on top, and re-uses the base's stored files (same blobs) unless they are replaced.
  class Versioning
    COLUMNS = %i[display_mode option_mode option_count question_text correct_options numeric_answer numeric_min numeric_max
                 solution_text model_answer].freeze

    NOT_NULL = %i[display_mode option_mode option_count correct_options].freeze

    def self.create!(...)
      new(...).create!
    end

    # Answer-key columns that make no sense for the answer type are cleared so versions compare cleanly.
    def self.normalize_key(values, answer_type)
      values = values.dup
      case answer_type.to_s
      when 'single', 'multiple' then values.merge!(numeric_answer: nil, numeric_min: nil, numeric_max: nil)
      when 'numerical'
        values[:correct_options] = []
        values[:option_mode] = 'in_image'
      else values.merge!(correct_options: [], numeric_answer: nil, numeric_min: nil, numeric_max: nil, option_mode: 'in_image')
      end
      values
    end

    attr_reader :new_image

    def initialize(question:, content:, user:, base: nil, change_note: nil)
      @question = question
      @content = content
      @user = user
      @base = base
      @change_note = change_note
      @new_image = false
    end

    def create!
      version = QuestionVersion.new(question: @question, created_by: @user, change_note: @change_note,
                                    version_number: (@question.versions.maximum(:version_number) || 0) + 1)
      assign_columns(version)
      version.ocr_text = @base&.ocr_text unless @content[:question_image]
      version.save!
      attach_question_image(version)
      attach_solution_image(version)
      attach_reference_images(version)
      build_options(version)
      version
    end

    private

    def assign_columns(version) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      values = {}
      COLUMNS.each do |c|
        if @content.key?(c) then values[c] = @content[c]
        elsif @base then values[c] = @base.public_send(c)
        end
      end
      values = self.class.normalize_key(values, @question.answer_type)
      values.each { |k, v| version[k] = v unless v.nil? && NOT_NULL.include?(k) }
      version.correct_options ||= []
    end

    def attach_question_image(version)
      if (upload = @content[:question_image])
        @new_image = true
        version.original_image.attach(io: upload.open_io, filename: upload.filename, content_type: upload.content_type)
        processed = Images::Processor.call(path: upload.path, content_type: upload.content_type, filename: upload.filename)
        if processed
          version.question_image.attach(io: processed.file, filename: processed.filename, content_type: processed.content_type)
        else
          version.question_image.attach(version.original_image.blob)
        end
      elsif @base
        reuse(version.question_image, @base.question_image)
        reuse(version.original_image, @base.original_image)
      end
    end

    def attach_solution_image(version)
      if (upload = @content[:solution_image])
        attach_processed(version.solution_image, upload)
      elsif @base && !@content[:remove_solution_image]
        reuse(version.solution_image, @base.solution_image)
      end
    end

    def attach_reference_images(version)
      removed = Array(@content[:remove_reference_image_ids])
      @base&.reference_images&.each do |att|
        version.reference_images.attach(att.blob) unless removed.include?(att.id)
      end
      Array(@content[:reference_images]).each { |upload| attach_processed(version.reference_images, upload) }
    end

    def build_options(version)
      return unless version.option_mode == 'separate' && %w[single multiple].include?(@question.answer_type)

      sources = @content.key?(:options) ? @content[:options] : base_options
      sources.each_with_index do |src, i|
        option = version.options.create!(label: src[:label], body_text: src[:body_text], position: src[:position] || i)
        attach_option_image(option, src)
      end
    end

    def base_options
      return [] unless @base

      @base.options.map { |o| { label: o.label, body_text: o.body_text, position: o.position, existing: o } }
    end

    def attach_option_image(option, src)
      if src[:image]
        attach_processed(option.image, src[:image])
      elsif src[:existing]
        reuse(option.image, src[:existing].image)
      elsif @base && !src[:remove_image]
        previous = @base.options.find { |o| o.label == src[:label] }
        reuse(option.image, previous.image) if previous
      end
    end

    def attach_processed(attachable, upload)
      processed = Images::Processor.call(path: upload.path, content_type: upload.content_type, filename: upload.filename)
      if processed
        attachable.attach(io: processed.file, filename: processed.filename, content_type: processed.content_type)
      else
        attachable.attach(io: upload.open_io, filename: upload.filename, content_type: upload.content_type)
      end
    end

    def reuse(target, source)
      target.attach(source.blob) if source&.attached?
    end
  end
end
