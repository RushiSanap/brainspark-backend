# Factories for the student exam-taking engine specs. Prefixed `eng_` so they never collide with other areas' factories.
# Times default to the worked example of the requirements: window 14:00-15:00, hard login 14:30, hard end 15:15, 60 minutes.
FactoryBot.define do
  factory :eng_student, class: 'User' do
    sequence(:username) { |n| "engstudent#{n}" }
    sequence(:name) { |n| "Engine Student #{n}" }
    password { 'password123' }
    role { 'student' }

    transient do
      batch { nil }
      extra_time_percent { 0 }
    end

    after(:create) do |user, ev|
      user.create_student_profile!(batch: ev.batch || create(:batch), roll_number: "R#{user.id}", extra_time_percent: ev.extra_time_percent)
    end
  end

  factory :eng_exam, class: 'Exam' do
    association :creator, factory: %i[user admin]
    sequence(:title) { |n| "Engine Exam #{n}" }
    status { 'published' }
    published_at { Time.zone.local(2026, 11, 1, 9, 0) }
    duration_minutes { 60 }
    window_start_at { Time.zone.local(2026, 11, 2, 14, 0) }
    window_end_at { Time.zone.local(2026, 11, 2, 15, 0) }
    hard_login_at { Time.zone.local(2026, 11, 2, 14, 30) }
    hard_end_at { Time.zone.local(2026, 11, 2, 15, 15) }
    result_publish_mode { 'manual' }
    allow_back { true }
    navigation { 'free' }
    early_submit { 'allowed' }
    timer_mode { 'continuous' }
    result_visibility { 'own_rank' }

    trait :demo do
      is_demo { true }
      window_start_at { nil }
      window_end_at { nil }
      hard_login_at { nil }
      hard_end_at { nil }
    end
  end

  factory :eng_part, class: 'ExamPart' do
    association :exam, factory: :eng_exam
    sequence(:name) { |n| "Part #{n}" }
    sequence(:position) { |n| n }
  end
end
