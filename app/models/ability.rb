class Ability
  include CanCan::Ability

  # Coarse role rules. Fine-grained checks (e.g. "teacher may only use their assigned batches")
  # live in the services that perform the action.
  def initialize(user)
    return unless user

    if user.admin?
      can :manage, :all
    elsif user.teacher?
      subject_ids = user.teacher_subjects.pluck(:subject_id)

      can :read, [Subject, Section, Chapter, Topic, TargetExam, Grade, Location, Course, Batch]
      can :read, Question
      can %i[create update archive], Question, subject_id: subject_ids
      can :manage, Exam, creator_id: user.id
      can :read, Exam
      can :read, [Result, Attempt, Objection]
      can :manage, Announcement, author_id: user.id
    elsif user.student?
      can :read, Notification, user_id: user.id
      can :read, Announcement
    end
  end
end
