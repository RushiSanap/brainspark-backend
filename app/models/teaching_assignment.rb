# A teacher teaches a subject in a class (a class at a location), or only in one batch of it. A subject has one
# teacher for the whole class (no batch) or one per batch, never both at once.
class TeachingAssignment < ApplicationRecord
  belongs_to :teacher, class_name: 'User', inverse_of: :teaching_assignments
  belongs_to :subject
  belongs_to :course
  belongs_to :batch, optional: true

  validate :teacher_teaches_subject
  validate :subject_taught_in_class
  validate :batch_studies_subject
  validate :no_other_teacher_in_the_way

  private

  def teacher_teaches_subject
    return if teacher.nil? || subject.nil?

    errors.add(:base, 'Only teachers can be assigned') unless teacher.teaches?
    errors.add(:subject, "is not one of #{teacher.name}'s subjects") unless teacher.teacher_subjects.exists?(subject_id: subject_id)
  end

  def subject_taught_in_class
    return if subject.nil? || course.nil?

    errors.add(:subject, "is not taught in #{course.grade.name}") unless SubjectGrade.exists?(subject_id: subject_id,
                                                                                              grade_id: course.grade_id)
  end

  def batch_studies_subject
    return if batch.nil? || course.nil? || subject.nil?

    if batch.course_id != course_id || batch.default_batch
      errors.add(:batch, 'is not a batch of this class')
    elsif !batch.batch_subjects.exists?(subject_id: subject_id)
      errors.add(:batch, "does not study #{subject.name}")
    end
  end

  # A whole-class assignment overlaps every batch of the class, so it clashes with any other row for the subject there;
  # a batch assignment only clashes with the same batch or a whole-class row.
  def no_other_teacher_in_the_way
    return if subject.nil? || course.nil?

    others = TeachingAssignment.where(subject_id: subject_id, course_id: course_id).where.not(id: id)
    others = others.where(batch_id: [nil, batch_id]) if batch_id
    return unless others.exists?

    errors.add(:subject, batch_id ? 'already has a teacher in this batch' : 'already has a teacher in this class')
  end
end
