module Announcements
  # Validates and normalises an audience hash: { all: true } or any of location_ids, grade_ids, batch_ids.
  #   Announcements::Audience.normalize(params) -> { 'all' => true } | { 'location_ids' => [1], 'batch_ids' => [4, 5] }
  module Audience
    KEYS = %w[location_ids grade_ids batch_ids].freeze
    MODELS = { 'location_ids' => Location, 'grade_ids' => Grade, 'batch_ids' => Batch }.freeze

    def self.normalize(raw) # rubocop:disable Metrics/CyclomaticComplexity
      raw = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
      raw = raw.stringify_keys
      return { 'all' => true } if ActiveModel::Type::Boolean.new.cast(raw['all'])

      result = KEYS.each_with_object({}) do |key, hash|
        ids = Array(raw[key]).compact_blank.map(&:to_i).uniq
        next if ids.empty?

        missing = ids - MODELS.fetch(key).unscoped.where(id: ids).pluck(:id)
        raise UnprocessableError, "Unknown #{key.delete_suffix('_ids').humanize.downcase} ids: #{missing.join(', ')}." if missing.any?

        hash[key] = ids
      end
      raise UnprocessableError, 'Choose who should see this announcement (everyone, or locations, classes or batches).' if result.empty?

      result
    end
  end
end
