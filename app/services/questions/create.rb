module Questions
  # Creates a question with version #1. Returns the Question.
  class Create < BaseService
    STATUSES = %w[draft ready].freeze

    # hold: true saves the question with the internal `imported` status (a template upload row waiting for its owner's decision).
    def initialize(user:, attrs:, extra_tags: [], enqueue_ocr: true, hold: false)
      super()
      @hold = hold
      @user = user
      @input = Questions::Input.new(attrs)
      @extra_tags = extra_tags
      @enqueue_ocr = enqueue_ocr
    end

    def call
      topic = find_topic
      Questions::Access.assert_write!(@user, topic.chapter.section.subject_id)
      meta = @input.metadata
      status = meta[:status].presence || 'draft'
      raise UnprocessableError, 'status must be draft or ready.' unless STATUSES.include?(status)

      content = @input.content
      nature, answer_type = resolve_types
      validate_key!(answer_type, content, status, meta)

      question = persist(topic, nature, answer_type, status, meta, content)
      QuestionOcrJob.perform_later(question.id, question.current_version_id) if @enqueue_ocr && question.ocr_status == 'pending'
      question
    end

    private

    def find_topic
      id = @input.attrs[:topic_id]
      raise UnprocessableError, 'topic_id is required.' if id.blank?

      topic = Topic.includes(chapter: { section: :subject }).find_by(id: id)
      raise UnprocessableError, 'Topic not found.' unless topic

      archived = [topic, topic.chapter, topic.chapter.section, topic.chapter.section.subject].find(&:archived?)
      raise UnprocessableError, "#{archived.name} is archived. Choose an active topic." if archived

      topic
    end

    def resolve_types
      nature = @input.nature || 'objective'
      answer_type = @input.answer_type || (nature == 'subjective' ? 'subjective' : 'single')
      raise UnprocessableError, 'nature must be objective or subjective.' unless Question.natures.key?(nature)
      unless Question.answer_types.key?(answer_type)
        raise UnprocessableError,
              'answer_type must be single, multiple, numerical or subjective.'
      end

      [nature, answer_type]
    end

    def validate_key!(answer_type, content, status, meta)
      errors = Questions::Readiness.errors(answer_type: answer_type, content: content, strict: status == 'ready',
                                           target_exam_count: Array(meta[:target_exam_ids]).size)
      raise UnprocessableError, errors if errors.any?
    end

    def persist(topic, nature, answer_type, status, meta, content) # rubocop:disable Metrics/ParameterLists
      question = nil
      ActiveRecord::Base.transaction do
        question = Question.new(topic: topic, nature: nature, answer_type: answer_type, status: 'draft', created_by: @user,
                                difficulty: meta[:difficulty] || 'medium', source: meta[:source], year: meta[:year],
                                tags: (meta[:tags] || []) + @extra_tags, ocr_status: content[:question_image] ? 'pending' : 'unavailable')
        question.save!
        Questions::Taggings.sync(question, target_exam_ids: meta[:target_exam_ids], grade_ids: meta[:grade_ids])
        version = Questions::Versioning.create!(question: question, content: content, user: @user, change_note: @input.change_note)
        question.update!(current_version: version, status: @hold ? 'imported' : status)
      end
      question.reload
    end
  end
end
