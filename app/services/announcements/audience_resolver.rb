module Announcements
  # The active students an announcement audience reaches.
  #   Announcements::AudienceResolver.call(audience: { 'location_ids' => [1] }) -> User relation
  # An audience with several keys is a union: a student matches if they are in any listed location, class or batch.
  class AudienceResolver < BaseService
    def initialize(audience:)
      super()
      @audience = (audience || {}).to_h.stringify_keys
    end

    def call
      students = User.where(role: 'student', active: true)
      return students if ActiveModel::Type::Boolean.new.cast(@audience['all'])

      joined = students.joins(student_profile: { batch: :course })
      conditions = [
        [:student_profiles, :batch_id, ids('batch_ids')],
        [:courses, :location_id, ids('location_ids')],
        [:courses, :grade_id, ids('grade_ids')]
      ].reject { |_, _, list| list.empty? }
      return User.none if conditions.empty?

      conditions.map { |table, column, list| joined.where(table => { column => list }) }.reduce(:or)
    end

    private

    def ids(key)
      Array(@audience[key]).compact_blank.map(&:to_i)
    end
  end
end
