# A class at a location with its settings, subjects and (non-default) batches.
# Expects the course loaded with location, grade, subjects and batches -> subjects.
# options: student_counts: { batch_id => active students } (optional precomputed hash, avoids N+1 on lists)
class CourseSerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/AbcSize
    {
      id: object.id,
      name: object.name,
      description: object.description,
      active: object.active,
      location: { id: object.location.id, name: object.location.name },
      grade: GradeSerializer.new(object.grade).as_json,
      has_batches: object.has_batches,
      has_batch_types: object.has_batch_types,
      batch_types: batch_types_shown,
      batch_names: batch_names_shown,
      subject_ids: subjects.map(&:id),
      subjects: subjects.map { |s| { id: s.id, name: s.name } },
      default_batch_id: default_batch&.id,
      batch_count: named.size,
      student_count: object.batches.select { |b| visible?(b) }.sum { |b| count_for(b) },
      batches: named.map { |b| batch_json(b) }
    }
  end

  private

  def default_batch
    @default_batch ||= object.batches.find { |b| b.default_batch && visible?(b) }
  end

  def named
    @named ||= object.batches.reject(&:default_batch).select { |b| visible?(b) }.sort_by(&:id)
  end

  # options[:visible_batch_ids] limits the batches shown (a teacher's); nil shows all.
  def visible?(batch)
    visible = options[:visible_batch_ids]
    visible.nil? || visible.include?(batch.id)
  end

  # For a restricted viewer the names and types offered are those of the batches they can see.
  def batch_names_shown
    return object.batch_names if options[:visible_batch_ids].nil?

    object.batch_names & named.map(&:name)
  end

  def batch_types_shown
    return object.batch_types if options[:visible_batch_ids].nil?

    object.batch_types & named.map(&:batch_type)
  end

  # A class with batches teaches whatever its batches teach; a class without batches has its own subjects.
  def subjects
    @subjects ||= if object.has_batches
                    named.flat_map(&:subjects).uniq(&:id).sort_by { |s| [s.position, s.name] }
                  else
                    object.subjects.to_a
                  end
  end

  def batch_json(batch)
    {
      id: batch.id, name: batch.name, batch_type: batch.batch_type, academic_year: batch.academic_year, active: batch.active,
      starts_on: batch.starts_on, ends_on: batch.ends_on,
      subject_ids: batch.subjects.map(&:id), subjects: batch.subjects.map { |s| { id: s.id, name: s.name } },
      student_count: count_for(batch)
    }
  end

  def count_for(batch)
    counts = options[:student_counts]
    return counts.fetch(batch.id, 0) if counts

    batch.student_profiles.joins(:user).where(users: { active: true }).count
  end
end
