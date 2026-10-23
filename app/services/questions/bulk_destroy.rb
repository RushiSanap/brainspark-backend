module Questions
  # Deletes many questions. Each question is handled on its own, so one failure never blocks the rest.
  # A question that was ever used in an exam cannot be deleted (it would corrupt past exams and results); with
  # archive_if_used it is archived instead, which hides it from the bank and from exam building.
  class BulkDestroy < BaseService
    MAX_IDS = 500
    Result = Struct.new(:deleted_ids, :archived_ids, :failed, keyword_init: true)

    def initialize(user:, ids:, archive_if_used: false)
      super()
      @user = user
      @ids = Array(ids).map(&:to_i).uniq
      @archive_if_used = archive_if_used
    end

    def call
      raise UnprocessableError, 'ids must be a non-empty list.' if @ids.empty?
      raise UnprocessableError, "At most #{MAX_IDS} questions can be deleted at once." if @ids.size > MAX_IDS

      questions = Question.where(id: @ids).index_by(&:id)
      result = Result.new(deleted_ids: [], archived_ids: [], failed: [])
      @ids.each { |id| handle(questions[id], id, result) }
      result
    end

    private

    def handle(question, id, result)
      return result.failed << { id: id, reason: 'not_found', errors: ['Question not found.'] } unless question

      Questions::Destroy.call(question: question, user: @user)
      result.deleted_ids << id
    rescue ConflictError => e
      archive_or_fail(question, id, e, result)
    rescue CanCan::AccessDenied
      result.failed << { id: id, reason: 'forbidden', errors: ['You may only delete your own questions in your subjects.'] }
    end

    def archive_or_fail(question, id, error, result)
      return result.failed << { id: id, reason: 'in_use', errors: [error.message] } unless @archive_if_used

      Questions::Lifecycle.archive(question: question, user: @user)
      result.archived_ids << id
    rescue CanCan::AccessDenied
      result.failed << { id: id, reason: 'forbidden', errors: ['You may not archive questions of this subject.'] }
    end
  end
end
