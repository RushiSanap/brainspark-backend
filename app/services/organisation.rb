module Organisation
  # Validates a list of subject ids from a request and returns them as unique integers.
  def self.subject_ids!(raw)
    ids = Array(raw).compact_blank.map(&:to_i).uniq
    missing = ids - Subject.unscoped.where(id: ids).pluck(:id)
    raise UnprocessableError, "Unknown subject ids: #{missing.join(', ')}." if missing.any?

    ids
  end
end
