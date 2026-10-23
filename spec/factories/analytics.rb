# rubocop:disable Rails/SkipsModelValidations
# Factories for the analytics / monitoring / objections specs. All names are prefixed `an_` so they never clash with
# factories of other areas. Data is written directly (no evaluation engine involved).
FactoryBot.define do
  factory :an_student, class: 'User' do
    transient do
      batch { nil }
      roll { nil }
    end
    sequence(:username) { |n| "an_student#{n}" }
    sequence(:name) { |n| "Student #{n}" }
    password { 'password123' }
    role { 'student' }

    after(:create) do |user, ev|
      user.create_student_profile!(batch: ev.batch, roll_number: ev.roll || user.id.to_s)
    end
  end

  factory :an_exam, class: 'Exam' do
    association :creator, factory: %i[user admin]
    sequence(:title) { |n| "Analytics Exam #{n}" }
    status { 'published' }
    duration_minutes { 60 }
    window_start_at { 2.days.ago.change(usec: 0) }
    window_end_at { window_start_at + 1.hour }
    hard_login_at { window_start_at + 30.minutes }
    hard_end_at { window_start_at + 2.hours }
    heartbeat_timeout_seconds { 30 }
    total_marks { 20 }
    total_questions { 5 }
  end

  factory :an_part, class: 'ExamPart' do
    association :exam, factory: :an_exam
    sequence(:name) { |n| "Part #{n}" }
  end

  factory :an_exam_question, class: 'ExamQuestion' do
    association :exam, factory: :an_exam
    exam_part { association :an_part, exam: exam }
    question { association :an_question_record, topic: association(:topic) }
    question_version { question.current_version }
    marks { 4 }
    negative_marks { 1 }
    sequence(:position)
  end

  factory :an_question_record, class: 'Question' do
    topic
    answer_type { 'single' }
    status { 'ready' }
    transient do
      key { 'A' }
      options { 4 }
    end

    after(:create) do |question, ev|
      version = question.versions.create!(version_number: 1, option_count: ev.options, display_mode: 'text', option_mode: 'in_image',
                                          question_text: "Question #{question.id}",
                                          correct_options: question.answer_type_numerical? ? [] : [ev.key])
      question.update_columns(current_version_id: version.id)
    end
  end

  factory :an_exam_student, class: 'ExamStudent' do
    association :exam, factory: :an_exam
    association :student, factory: :an_student
  end

  factory :an_attempt, class: 'Attempt' do
    association :exam, factory: :an_exam
    association :student, factory: :an_student
    attempt_number { 1 }
    status { 'submitted' }
    started_at { exam.window_start_at + 5.minutes }
    effective_end_at { started_at + 1.hour }
    base_duration_seconds { 3600 }
    submitted_at { started_at + 40.minutes }
    last_heartbeat_at { submitted_at }
    ip_address { '10.0.0.1' }
    user_agent { 'RSpec' }
  end

  factory :an_response, class: 'Response' do
    association :attempt, factory: :an_attempt
    association :exam_question, factory: :an_exam_question
    status { 'answered' }
    time_spent_seconds { 30 }
  end

  factory :an_result, class: 'Result' do
    association :attempt, factory: :an_attempt
    exam { attempt.exam }
    student { attempt.student }
    score { 0 }
    max_score { 20 }
  end

  factory :an_objection, class: 'Objection' do
    association :exam_question, factory: :an_exam_question
    association :student, factory: :an_student
    reason { 'The key looks wrong to me.' }
  end
end
# rubocop:enable Rails/SkipsModelValidations
