module Analytics
  # location_id / batch_id / batch_type filters shared by every analytics endpoint.
  class Filters
    BATCH_TYPE_FORMAT = Course::TYPE_FORMAT

    attr_reader :location_id, :batch_id, :batch_type

    def self.from_params(params)
      new(location_id: params[:location_id], batch_id: params[:batch_id], batch_type: params[:batch_type])
    end

    def initialize(location_id: nil, batch_id: nil, batch_type: nil)
      @location_id = location_id.presence&.to_i
      @batch_id = batch_id.presence&.to_i
      @batch_type = batch_type.presence
      raise UnprocessableError, 'batch_type is not valid' if @batch_type && !BATCH_TYPE_FORMAT.match?(@batch_type)
    end

    def to_h
      { location_id: location_id, batch_id: batch_id, batch_type: batch_type }
    end

    # Applies the filters to a relation that exposes the aliases b (batches) and l (locations).
    def apply(relation, location_expr: 'l.id')
      relation = relation.where("#{location_expr} = ?", location_id) if location_id
      relation = relation.where(b: { id: batch_id }) if batch_id
      relation = relation.where(b: { batch_type: batch_type }) if batch_type
      relation
    end
  end
end
