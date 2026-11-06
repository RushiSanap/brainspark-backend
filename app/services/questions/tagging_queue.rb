module Questions
  # The questions of ONE upload still to be decided, in upload order (oldest id first), plus where `current_id` sits in the queue.
  # Template uploads hold their rows as `imported` until the owner chooses Draft or Ready (a Draft choice leaves the queue);
  # screenshot uploads create drafts, which stay until they are finished.
  # Always one person's: the current user's, or (admins only) the user named by `uploader_id`.
  class TaggingQueue < BaseService
    def initialize(user:, upload_batch:, uploader_id: nil, current_id: nil)
      super()
      @user = user
      @batch = upload_batch.to_s.presence
      @uploader_id = user.admin? && uploader_id.present? ? uploader_id.to_i : user.id
      @current_id = current_id.presence&.to_i
    end

    def scope
      return Question.none unless @batch

      scope = Questions::Access.visible(@user, Question.where(status: pending_status, created_by_id: @uploader_id))
      scope.where('? = ANY (questions.tags)', "#{Questions::Input::BATCH_PREFIX}#{@batch}").order(:id)
    end

    def pending_status
      QuestionUpload.where(token: @batch).pick(:kind) == 'template' ? 'imported' : 'draft'
    end

    # { total:, current_id:, position:, previous_id:, next_id: }. With no current_id the first one is the current one.
    # When current_id has just been decided (no longer in the queue) previous/next are still its neighbours, so "Save & next" works.
    def call
      ids = scope.pluck(:id)
      current = @current_id || ids.first
      before = current ? ids.select { |id| id < current } : []
      after = current ? ids.select { |id| id > current } : []
      { total: ids.size, current_id: current, position: current ? before.size + 1 : nil,
        previous_id: before.last, next_id: after.first }
    end
  end
end
