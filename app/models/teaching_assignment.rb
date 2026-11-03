# A teacher teaches a subject in a class (a class at a location). A subject in a class has one teacher.
class TeachingAssignment < ApplicationRecord
  belongs_to :teacher, class_name: 'User', inverse_of: :teaching_assignments
  belongs_to :subject
  belongs_to :course

  validates :subject_id, uniqueness: { scope: :course_id, message: 'already has a teacher in this class' }
  validate :teacher_teaches_subject
  validate :subject_taught_in_class

  private

  def teacher_teaches_subject
    return if teacher.nil? || subject.nil?

    errors.add(:base, 'Only teachers can be assigned') unless teacher.teacher?
    errors.add(:subject, "is not one of #{teacher.name}'s subjects") unless teacher.teacher_subjects.exists?(subject_id: subject_id)
  end

  def subject_taught_in_class
    return if subject.nil? || course.nil?

    errors.add(:subject, "is not taught in #{course.grade.name}") unless SubjectGrade.exists?(subject_id: subject_id,
                                                                                              grade_id: course.grade_id)
  end
end
