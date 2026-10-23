module Questions
  # PATCH logic. Metadata-only edits update the Question; content / answer-key edits create a new QuestionVersion
  # (exams already built keep the version they were built with).
  class Update < BaseService
    SETTABLE_STATUSES = %w[draft ready].freeze
    SCALARS = %i[display_mode option_mode option_count question_text solution_text model_answer
                 numeric_answer numeric_min numeric_max].freeze

    attr_reader :new_version, :changeset

    def initialize(question:, user:, attrs:)
      super()
      @question = question
      @user = user
      @input = Questions::Input.new(attrs)
    end

    def call
      Questions::Access.assert_write!(@user, @question.subject_id)
      @meta = @input.metadata
      @content = @input.content
      @base = @question.current_version
      topic = resolve_topic
      @nature, @answer_type = resolve_types
      @content_changed = content_changed?

      validate_status!
      validate_key!
      ActiveRecord::Base.transaction { persist(topic) }
      enqueue_ocr
      @question.reload
    end

    def version_created? = @new_version.present?

    private

    def resolve_topic
      return nil unless @input.key?(:topic_id)

      topic = Topic.includes(chapter: { section: :subject }).find_by(id: @input.attrs[:topic_id])
      raise UnprocessableError, 'Topic not found.' unless topic

      Questions::Access.assert_write!(@user, topic.chapter.section.subject_id)
      topic.id == @question.topic_id ? nil : topic
    end

    def resolve_types
      nature = @input.nature || @question.nature
      answer_type = @input.answer_type || (@input.nature == 'subjective' ? 'subjective' : @question.answer_type)
      raise UnprocessableError, 'nature must be objective or subjective.' unless Question.natures.key?(nature)
      unless Question.answer_types.key?(answer_type)
        raise UnprocessableError,
              'answer_type must be single, multiple, numerical or subjective.'
      end

      [nature, answer_type]
    end

    def final_status
      @meta[:status].presence || @question.status
    end

    def validate_status!
      return unless @meta[:status]

      raise UnprocessableError, 'This question is archived. Unarchive it first.' if @question.archived?
      return if SETTABLE_STATUSES.include?(@meta[:status])

      raise UnprocessableError, 'status must be draft or ready. Use the archive and flag_review actions for the other states.'
    end

    def validate_key!
      strict = final_status == 'ready'
      return unless strict || @content_changed

      exam_ids = @meta.key?(:target_exam_ids) ? @meta[:target_exam_ids] : @question.target_exam_ids
      errors = Questions::Readiness.errors(answer_type: @answer_type, content: @content, base: @base, strict: strict,
                                           target_exam_count: exam_ids.size)
      return if errors.empty?

      errors << 'Set the status to draft to save it as incomplete.' if @question.ready? && @meta[:status].nil?
      raise UnprocessableError, errors
    end

    def persist(topic)
      attrs = @meta.slice(:difficulty, :source, :year)
      attrs[:topic] = topic if topic
      attrs[:tags] = merge_tags(@meta[:tags]) if @meta.key?(:tags)
      attrs[:nature] = @nature
      attrs[:answer_type] = @answer_type
      attrs[:status] = @meta[:status] if @meta[:status]
      attrs[:review_reason] = nil if @meta[:status] == 'ready'
      @question.assign_attributes(attrs)
      @question.save!
      @changeset = @question.saved_changes.except('updated_at')
      Questions::Taggings.sync(@question, target_exam_ids: @meta[:target_exam_ids], grade_ids: @meta[:grade_ids])
      create_version if @content_changed
    end

    def create_version
      builder = Questions::Versioning.new(question: @question, content: @content, user: @user, base: @base, change_note: @input.change_note)
      @new_version = builder.create!
      @new_image = builder.new_image
      @question.update!(current_version: @new_version)
      @question.update!(ocr_status: @new_version.question_image.attached? ? 'pending' : 'unavailable') if builder.new_image
    end

    def enqueue_ocr
      QuestionOcrJob.perform_later(@question.id, @new_version.id) if @new_version && @new_image
    end

    # Keeps the hidden "batch:<token>" tag when the caller replaces the visible tags.
    def merge_tags(tags)
      @question.tags.select { |t| t.start_with?(Questions::Input::BATCH_PREFIX) } + tags
    end

    def content_changed? # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      return true if @answer_type != @question.answer_type
      return true if @content.values_at(:question_image, :solution_image).any? || @content[:reference_images].present?
      return true if Array(@content[:remove_reference_image_ids]).any? || @content[:remove_solution_image]
      return true if @content.key?(:options) && options_changed?

      SCALARS.any? { |key| @content.key?(key) && normalized(@base.public_send(key)) != normalized(@content[key]) } ||
        (@content.key?(:correct_options) && @base.correct_options.sort != @content[:correct_options])
    end

    def normalized(value)
      value.respond_to?(:strip) ? value.strip.presence : value
    end

    def options_changed?
      return true if @content[:options].any? { |o| o[:image] || o[:remove_image] }

      current = @base.options.map { |o| [o.label, o.body_text.to_s] }.sort
      incoming = @content[:options].map { |o| [o[:label], o[:body_text].to_s] }.sort
      current != incoming
    end
  end
end
