module Users
  # Puts a student into a batch (or removes them from any batch when `batch` is nil) and keeps the enrollment history:
  # the open BatchEnrollment is closed and a new one opened. Returns true when the student's batch actually changed.
  class AssignBatch < BaseService
    def initialize(profile:, batch:, on: Date.current)
      super()
      @profile = profile
      @batch = batch
      @on = on
    end

    def call
      changed = @profile.batch_id != @batch&.id
      @profile.update!(batch: @batch) if changed
      close_stale_enrollments
      open_enrollment
      changed
    end

    private

    def open_enrollments
      @profile.batch_enrollments.where(ended_on: nil)
    end

    def close_stale_enrollments
      open_enrollments.where.not(batch_id: @batch&.id).update_all(ended_on: @on, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    end

    def open_enrollment
      return if @batch.nil? || open_enrollments.exists?(batch_id: @batch.id)

      @profile.batch_enrollments.create!(batch: @batch, started_on: @on)
    end
  end
end
