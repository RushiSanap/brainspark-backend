# Shared fields of Subject/Section/Chapter/Topic.
# options: counts: { id => { total:, ready:, draft:, ... } } (optional, adds question_counts)
class TaxonomyNodeSerializer < BaseSerializer
  def as_json(*)
    data = base
    data[:question_counts] = counts_for(object.id) if options[:counts]
    data.merge(extra)
  end

  private

  def base
    { id: object.id, name: object.name, position: object.position, archived: object.archived?, archived_at: time(object.archived_at) }
  end

  def extra = {}

  def counts_for(id)
    c = options[:counts][id]
    { total: c[:total], ready: c[:ready], draft: c[:draft], needs_review: c[:needs_review], archived: c[:archived] }
  end
end
