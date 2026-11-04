module Questions
  # The draft questions waiting to be tagged, in upload order (oldest id first), plus where `current_id` sits in the queue.
  class TaggingQueue < BaseService
    def initialize(user:, upload_batch: nil, mine: false, current_id: nil)
      super()
      @user = user
      @batch = upload_batch.presence
      @mine = mine
      @current_id = current_id.presence&.to_i
    end

    def scope
      scope = Questions::Access.visible(@user, Question.where(status: 'draft'))
      scope = scope.where(created_by_id: @user.id) if @mine
      scope = scope.where('? = ANY (questions.tags)', "#{Questions::Input::BATCH_PREFIX}#{@batch}") if @batch
      scope.order(:id)
    end

    # { total:, current_id:, position:, previous_id:, next_id: }. With no current_id the first draft is the current one.
    # When current_id is no longer a draft (just saved) previous/next are still its neighbours, so "Save & next" works.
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
