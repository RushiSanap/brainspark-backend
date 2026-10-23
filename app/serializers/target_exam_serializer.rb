class TargetExamSerializer < BaseSerializer
  def as_json(*)
    { id: object.id, name: object.name, position: object.position, active: object.active }
  end
end
