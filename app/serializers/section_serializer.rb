class SectionSerializer < TaxonomyNodeSerializer
  private

  def extra = { subject_id: object.subject_id, grade_id: object.grade_id, grade_name: object.grade.name, is_default: object.is_default }
end
