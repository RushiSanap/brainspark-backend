# Makes a teacher a teacher of a batch the way the app now works out access: they teach a subject in the batch's class,
# and the batch studies that subject. The subject defaults to one the batch already has (or a new one).
module TeachingHelpers
  include FactoryBot::Syntax::Methods

  def assign_teacher(teacher, batch, subject: nil)
    subject ||= batch.subjects.first || create(:subject)
    BatchSubject.find_or_create_by!(batch: batch, subject: subject)
    SubjectGrade.find_or_create_by!(subject: subject, grade: batch.course.grade)
    teacher.teacher_subjects.find_or_create_by!(subject: subject)
    TeachingAssignment.find_or_create_by!(teacher: teacher, subject: subject, course: batch.course)
  end
end

RSpec.configure { |config| config.include TeachingHelpers }
