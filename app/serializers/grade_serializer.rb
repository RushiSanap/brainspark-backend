class GradeSerializer < BaseSerializer
  def as_json(*)
    { id: object.id, level: object.level, name: object.name }
  end
end
