module Analytics
  # location_id / grade_id (the class) / batch_id / batch_type filters shared by every analytics endpoint, each taking one value or several
  # (a list, or "1,2" as the web app sends it). Several values of one filter match any of them; different filters all have to match.
  # Ids must be whole numbers and batch types must match Course::TYPE_FORMAT; anything else, or a nested param, is a 422.
  class Filters
    BATCH_TYPE_FORMAT = Course::TYPE_FORMAT
    ID_FORMAT = /\A\d+\z/

    attr_reader :location_ids, :grade_ids, :batch_ids, :batch_types

    def self.from_params(params)
      new(location_id: params[:location_id], grade_id: params[:grade_id], batch_id: params[:batch_id], batch_type: params[:batch_type])
    end

    def initialize(location_id: nil, grade_id: nil, batch_id: nil, batch_type: nil)
      @location_ids = ids(location_id, 'location_id')
      @grade_ids = ids(grade_id, 'grade_id')
      @batch_ids = ids(batch_id, 'batch_id')
      @batch_types = list(batch_type, 'batch_type')
      raise UnprocessableError, 'batch_type is not valid' unless @batch_types.all? { |t| BATCH_TYPE_FORMAT.match?(t) }
    end

    # Echoed in responses: nothing as nil, one value as itself, several as a list.
    def to_h
      { location_id: shown(location_ids), grade_id: shown(grade_ids), batch_id: shown(batch_ids), batch_type: shown(batch_types) }
    end

    # Applies the filters to a relation that exposes the aliases b (batches), c (courses) and l (locations).
    def apply(relation, location_expr: 'l.id')
      relation = relation.where("#{location_expr} IN (?)", location_ids) if location_ids.any?
      relation = relation.where(c: { grade_id: grade_ids }) if grade_ids.any?
      relation = relation.where(b: { id: batch_ids }) if batch_ids.any?
      relation = relation.where(b: { batch_type: batch_types }) if batch_types.any?
      relation
    end

    private

    # A scalar, a list, or "1,2"; a hash or nested param (location_id[x]=1) is refused.
    def list(value, name)
      raise UnprocessableError, "#{name} must be a value or a list of values" if nested?(value)

      Array(value).flatten.flat_map do |v|
        raise UnprocessableError, "#{name} must be a value or a list of values" if nested?(v)

        v.to_s.split(',')
      end.map(&:strip).compact_blank.uniq
    end

    def ids(value, name)
      list(value, name).map do |v|
        raise UnprocessableError, "#{name} must be whole numbers (got #{v.inspect})" unless ID_FORMAT.match?(v)

        v.to_i
      end
    end

    def nested?(value) = value.is_a?(Hash) || value.respond_to?(:to_unsafe_h)

    def shown(values) = values.size > 1 ? values : values.first
  end
end
