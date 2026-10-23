# Plain-Ruby serializer: subclasses define #as_json returning a Hash.
class BaseSerializer
  attr_reader :object, :options

  def initialize(object, **options)
    @object = object
    @options = options
  end

  def self.collection(records, **options)
    records.map { |r| new(r, **options).as_json }
  end

  def as_json(*)
    raise NotImplementedError
  end

  private

  def time(value)
    value&.iso8601
  end
end
