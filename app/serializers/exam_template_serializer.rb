# object: ExamTemplate or a built-in template Hash (Exams::BuiltinTemplates)
class ExamTemplateSerializer < BaseSerializer
  def as_json(*)
    return builtin if object.is_a?(Hash)

    { id: object.id, name: object.name, builtin: false, description: nil, config: object.config,
      creator: object.creator && { id: object.creator.id, name: object.creator.name }, created_at: time(object.created_at) }
  end

  private

  def builtin
    object.slice(:id, :name, :builtin, :description, :config).merge(creator: nil, created_at: nil)
  end
end
