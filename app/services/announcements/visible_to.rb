module Announcements
  # Announcements a user is allowed to see.
  #   students / teachers: current ones (published, not expired) whose audience includes them
  #   admin: current ones, or everything with scope: 'all'.
  #   teacher with scope: 'all': also their own announcements (any status).
  class VisibleTo < BaseService
    def initialize(user:, scope: nil)
      super()
      @user = user
      @all = scope.to_s == 'all'
    end

    def call
      return (@all ? Announcement.all : Announcement.current) if @user.admin?

      matching = Announcement.current.select { |a| reaches_user?(a.audience) }.map(&:id)
      relation = Announcement.where(id: matching)
      relation = relation.or(Announcement.where(author_id: @user.id)) if @all && @user.teacher?
      relation
    end

    private

    def reaches_user?(audience)
      audience = audience.to_h.stringify_keys
      return true if audience['all'] == true

      keys.any? { |key, ids| Array(audience[key]).map(&:to_i).intersect?(ids) }
    end

    def keys
      @keys ||= begin
        batches = @user.student? ? Array(@user.student_profile&.batch_id) : @user.teacher_batches.pluck(:batch_id)
        courses = Course.where(id: Batch.where(id: batches).select(:course_id))
        { 'batch_ids' => batches, 'location_ids' => courses.distinct.pluck(:location_id), 'grade_ids' => courses.distinct.pluck(:grade_id) }
      end
    end
  end
end
