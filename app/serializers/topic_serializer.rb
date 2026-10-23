class TopicSerializer < TaxonomyNodeSerializer
  private

  def extra = { chapter_id: object.chapter_id }
end
