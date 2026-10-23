# options: grade_ids_by_subject: { subject_id => [class ids] } (avoids N+1 in lists)
class SubjectSerializer < TaxonomyNodeSerializer
  private

  def extra
    by_subject = options[:grade_ids_by_subject] || Taxonomy::Tree.grade_ids_by_subject([object.id])
    { grade_ids: by_subject.fetch(object.id, []) }
  end
end
