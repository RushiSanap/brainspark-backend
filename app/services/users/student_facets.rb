module Users
  # What the student filters can offer: only the locations, classes, batch types and batches that have students, each
  # narrowed by the other filters (so picking a location leaves only the classes taught there). A facet ignores its own
  # filter, which keeps the chosen values listed so more can be added.
  #   Users::StudentFacets.call(params: { location_id: '3', active: 'true' }, batch_ids: nil)
  class StudentFacets < BaseService
    OWN_PARAMS = { locations: :location_id, grades: :grade_id, batch_types: :batch_type, batches: :batch_id }.freeze

    def initialize(params:, batch_ids: nil)
      super()
      @params = params.to_h.symbolize_keys.merge(role: 'student')
      @batch_ids = batch_ids
    end

    def call
      { locations: locations, grades: grades, batch_types: batch_types, batches: batches }
    end

    private

    def students_for(facet)
      Users::Search.new(params: @params.except(OWN_PARAMS.fetch(facet), :sort, :dir), batch_ids: @batch_ids).relation.reorder(nil)
    end

    def locations
      counts = students_for(:locations).group('courses.location_id').count.except(nil)
      Location.where(id: counts.keys).order(Arel.sql('lower(name)')).map { |l| { id: l.id, name: l.name, count: counts[l.id] } }
    end

    def grades
      counts = students_for(:grades).group('courses.grade_id').count.except(nil)
      Grade.where(id: counts.keys).map { |g| { id: g.id, level: g.level, name: g.name, count: counts[g.id] } }
    end

    def batch_types
      counts = students_for(:batch_types).group('batches.batch_type').count.except(nil)
      counts.sort_by { |type, _| [type == 'standard' ? 1 : 0, type] }.map { |type, count| { value: type, count: count } }
    end

    def batches
      counts = students_for(:batches).group('student_profiles.batch_id').count.except(nil)
      found = Batch.where(id: counts.keys).includes(course: %i[location grade])
      found.sort_by { |b| [b.course.location.name.downcase, b.course.grade.level, b.id] }.map do |b|
        { id: b.id, name: b.name, batch_type: b.batch_type, academic_year: b.academic_year, default_batch: b.default_batch,
          location: { id: b.course.location.id, name: b.course.location.name }, grade: GradeSerializer.new(b.course.grade).as_json,
          count: counts[b.id] }
      end
    end
  end
end
