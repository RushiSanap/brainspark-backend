# The assignment rows of an exam in the shape the wizard edits: ids per kind plus labelled rows.
# object: Exam
class ExamAssignmentsSerializer < BaseSerializer
  def as_json(*)
    rows = object.assignments.to_a
    grades = rows.select { |r| r.assignable_type == 'Grade' }
    {
      grade_ids: grades.map(&:assignable_id).uniq,
      location_ids: grades.filter_map(&:location_id).uniq,
      batch_ids: ids_of(rows, 'Batch'),
      student_ids: ids_of(rows, 'User'),
      rows: rows.map { |r| row(r) }
    }
  end

  private

  def ids_of(rows, type)
    rows.select { |r| r.assignable_type == type }.map(&:assignable_id)
  end

  def row(assignment)
    { id: assignment.id, type: assignment.assignable_type, assignable_id: assignment.assignable_id, location_id: assignment.location_id,
      label: label(assignment) }
  end

  def label(assignment)
    @labels ||= {
      'Grade' => Grade.unscoped.where(id: ids_of(object.assignments.to_a, 'Grade')).to_h { |g| [g.id, g.name] },
      'Batch' => Batch.includes(course: %i[grade location]).where(id: ids_of(object.assignments.to_a, 'Batch')).to_h do |b|
        [b.id, b.display_name]
      end,
      'User' => User.where(id: ids_of(object.assignments.to_a, 'User')).to_h { |u| [u.id, u.name] }
    }
    @labels.dig(assignment.assignable_type, assignment.assignable_id)
  end
end
