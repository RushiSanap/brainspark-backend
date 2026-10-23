module Questions
  # Called by the exams area when questions go into an exam (or an exam is published).
  module UsageTracker
    module_function

    # Increments usage_count and sets last_used_at for each question id (each id counted once per call).
    def record_exam_use(question_ids:, at: Time.current)
      ids = Array(question_ids).compact.map(&:to_i).uniq
      return 0 if ids.empty?

      Question.where(id: ids).update_all(['usage_count = usage_count + 1, last_used_at = ?, updated_at = ?', at, Time.current]) # rubocop:disable Rails/SkipsModelValidations
    end
  end
end
