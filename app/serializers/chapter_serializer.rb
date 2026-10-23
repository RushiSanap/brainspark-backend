class ChapterSerializer < TaxonomyNodeSerializer
  private

  def extra = { section_id: object.section_id }
end
