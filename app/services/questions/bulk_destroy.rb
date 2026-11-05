module Questions
  # Deletes many questions. Each question is handled on its own, so one failure never blocks the rest.
  # A question that was ever used in an exam cannot be deleted (it would corrupt past exams and results); it is reported per id
  # with reason `in_use`.
  class BulkDestroy < BaseService
    MAX_IDS = 500
    Result = Struct.new(:deleted_ids, :failed, keyword_init: true)

    def initialize(user:, ids:)
      super()
      @user = user
      @ids = Array(ids).map(&:to_i).uniq
    end

    def call
      raise UnprocessableError, 'ids must be a non-empty list.' if @ids.empty?
      raise UnprocessableError, "At most #{MAX_IDS} questions can be deleted at once." if @ids.size > MAX_IDS

      questions = Question.where(id: @ids).index_by(&:id)
      result = Result.new(deleted_ids: [], failed: [])
      @ids.each { |id| handle(questions[id], id, result) }
      result
    end

    private

    def handle(question, id, result)
      return result.failed << { id: id, reason: 'not_found', errors: ['Question not found.'] } unless question

      Questions::Destroy.call(question: question, user: @user)
      result.deleted_ids << id
    rescue ConflictError => e
      result.failed << { id: id, reason: Questions::Destroy.blocker(question)&.first.to_s, errors: [e.message] }
    rescue CanCan::AccessDenied
      result.failed << { id: id, reason: 'forbidden', errors: ['You may only delete your own questions in your subjects.'] }
    end
  end
end
