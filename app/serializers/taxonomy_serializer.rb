# The full tree. object: Taxonomy::Tree::Result. options: editable_subject_ids: nil (all) or [ids]
class TaxonomySerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
    sections = object.sections.group_by(&:subject_id)
    chapters = object.chapters.group_by(&:section_id)
    topics = object.topics.group_by(&:chapter_id)

    object.subjects.map do |subject|
      node(SubjectSerializer, subject, :subject, grade_ids_by_subject: object.subject_grade_ids).merge(
        can_edit_questions: editable?(subject.id),
        manageable_grade_ids: manageable(subject),
        sections: (sections[subject.id] || []).map do |section|
          node(SectionSerializer, section, :section).merge(
            chapters: (chapters[section.id] || []).map do |chapter|
              node(ChapterSerializer, chapter, :chapter).merge(
                topics: (topics[chapter.id] || []).map { |topic| node(TopicSerializer, topic, :topic) }
              )
            end
          )
        end
      )
    end
  end

  private

  def node(serializer, record, level, **extra)
    serializer.new(record, counts: object.counts[level], **extra).as_json
  end

  # The classes of the subject the viewer may set up (sections, chapters, topics): all for admins, their own for teachers.
  def manageable(subject)
    taught_in = object.subject_grade_ids.fetch(subject.id, [])
    options[:access] ? options[:access].manageable_grade_ids(subject.id, taught_in) : taught_in
  end

  def editable?(subject_id)
    options[:editable_subject_ids].nil? || options[:editable_subject_ids].include?(subject_id)
  end
end
