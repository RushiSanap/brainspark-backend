module Questions
  # Applies the same metadata changes to many questions. Each question is handled on its own (own transaction and
  # permission check); failures are reported per id and do not stop the others.
  #
  # changes: difficulty, source, year, topic_id, status (draft | ready | archived), grade_ids, target_exam_ids (replace),
  #          add_target_exam_ids, tags (replace), add_tags, remove_tags
  class BulkUpdate < BaseService
    MAX_IDS = 500
    ALLOWED = %w[difficulty source year topic_id status grade_ids target_exam_ids add_target_exam_ids tags add_tags remove_tags].freeze
    Result = Struct.new(:updated_ids, :failed, keyword_init: true)

    def initialize(user:, ids:, changes:)
      super()
      @user = user
      @ids = Array(ids).map(&:to_i).uniq
      @changes = (changes.respond_to?(:to_unsafe_h) ? changes.to_unsafe_h : changes.to_h).with_indifferent_access
    end

    def call
      raise UnprocessableError, 'ids must be a non-empty list.' if @ids.empty?
      raise UnprocessableError, "At most #{MAX_IDS} questions can be updated at once." if @ids.size > MAX_IDS

      unknown = @changes.keys - ALLOWED
      raise UnprocessableError, "Unsupported changes: #{unknown.join(', ')}." if unknown.any?
      raise UnprocessableError, 'changes must not be empty.' if @changes.empty?

      questions = Question.where(id: @ids).includes(:target_exams).index_by(&:id)
      result = Result.new(updated_ids: [], failed: [])
      @ids.each { |id| apply_one(questions[id], id, result) }
      result
    end

    private

    def apply_one(question, id, result)
      return result.failed << { id: id, errors: ['Question not found.'] } unless question

      ActiveRecord::Base.transaction { change(question) }
      result.updated_ids << id
    rescue UnprocessableError => e
      result.failed << { id: id, errors: e.errors }
    rescue CanCan::AccessDenied
      result.failed << { id: id, errors: ['You may not edit questions of this subject.'] }
    rescue ActiveRecord::RecordInvalid => e
      result.failed << { id: id, errors: e.record.errors.full_messages }
    end

    def change(question)
      if @changes[:status] == 'archived'
        Questions::Lifecycle.archive(question: question, user: @user)
        attrs = attributes(question).except(:status)
        Questions::Update.call(question: question, user: @user, attrs: attrs) if attrs.any?
      else
        Questions::Update.call(question: question, user: @user, attrs: attributes(question))
      end
    end

    def attributes(question)
      attrs = @changes.slice(:difficulty, :source, :year, :topic_id, :status, :grade_ids, :target_exam_ids, :tags).to_h.symbolize_keys
      if @changes[:add_target_exam_ids]
        attrs[:target_exam_ids] = (question.target_exam_ids + Array(@changes[:add_target_exam_ids]).map(&:to_i)).uniq
      end
      tags = tag_changes(question, attrs)
      attrs[:tags] = tags if tags
      attrs
    end

    def tag_changes(question, attrs)
      return attrs[:tags] unless @changes[:add_tags] || @changes[:remove_tags]

      visible = (attrs[:tags] || question.tags.grep_v(/\A#{Questions::Input::BATCH_PREFIX}/o)).dup
      (visible + Array(@changes[:add_tags])).map(&:to_s) - Array(@changes[:remove_tags]).map(&:to_s)
    end
  end
end
