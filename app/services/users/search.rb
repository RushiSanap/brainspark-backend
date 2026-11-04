module Users
  # Filterable, sortable user query shared by /users, /students and /teachers.
  # params: role, q, batch_id, course_id, location_id, grade_id, batch_type, active, dir,
  #         sort (name|username|created_at|last_login_at|roll_number)
  # batch_id, course_id, location_id, grade_id and batch_type take one value or several (an array or a comma separated list).
  # batch_ids: restricts students to these batches (used for teachers, who only see their own batches).
  class Search < BaseService
    SORTS = {
      'name' => 'lower(users.name)', 'username' => 'lower(users.username)', 'created_at' => 'users.created_at',
      'last_login_at' => 'users.last_login_at', 'roll_number' => 'student_profiles.roll_number'
    }.freeze

    def initialize(params:, scope: User.all, batch_ids: nil)
      super()
      @params = params
      @scope = scope
      @batch_ids = batch_ids
    end

    def call
      sort(relation).preload(*PRELOADS).with_attached_photo
    end

    # The filtered users, not sorted or preloaded (what facet counts are made from).
    def relation
      rel = @scope.left_joins(student_profile: { batch: :course })
      rel = filter_basic(rel)
      rel = filter_org(rel)
      rel = search_text(rel)
      rel = rel.where(student_profiles: { batch_id: @batch_ids }) if @batch_ids
      rel
    end

    PRELOADS = [{ student_profile: { batch: { course: %i[location grade] } } }, :teacher_subjects, :teaching_assignments].freeze

    private

    def filter_basic(rel)
      rel = filter_role(rel) if @params[:role].present?
      rel = rel.where(users: { active: ActiveModel::Type::Boolean.new.cast(@params[:active]) }) if @params[:active].present?
      rel
    end

    # `teacher` means everyone who teaches: teachers and admins who also teach
    def filter_role(rel)
      @params[:role].to_s == 'teacher' ? rel.merge(User.teaching) : rel.where(users: { role: @params[:role] })
    end

    def filter_org(rel)
      rel = rel.where(student_profiles: { batch_id: ids(:batch_id) }) if @params[:batch_id].present?
      rel = rel.where(batches: { course_id: ids(:course_id) }) if @params[:course_id].present?
      rel = rel.where(courses: { location_id: ids(:location_id) }) if @params[:location_id].present?
      rel = rel.where(courses: { grade_id: ids(:grade_id) }) if @params[:grade_id].present?
      rel = rel.where(batches: { batch_type: list(:batch_type) }) if @params[:batch_type].present?
      rel
    end

    def list(key)
      Array(@params[key]).flat_map { |v| v.to_s.split(',') }.map(&:strip).compact_blank
    end

    def ids(key)
      list(key).map(&:to_i)
    end

    def search_text(rel)
      return rel if @params[:q].blank?

      like = "%#{ActiveRecord::Base.sanitize_sql_like(@params[:q].to_s.strip)}%"
      rel.where('users.name ILIKE :q OR users.username ILIKE :q OR users.email ILIKE :q OR users.mobile ILIKE :q ' \
                'OR student_profiles.roll_number ILIKE :q', q: like)
    end

    def sort(rel)
      column = SORTS.fetch(@params[:sort].to_s, SORTS['name'])
      direction = @params[:dir].to_s.downcase == 'desc' ? 'DESC' : 'ASC'
      rel.order(Arel.sql("#{column} #{direction} NULLS LAST"), 'users.id')
    end
  end
end
