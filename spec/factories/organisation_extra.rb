FactoryBot.define do
  factory :student_user, class: 'User' do
    transient do
      batch { nil }
      roll_number { nil }
    end

    sequence(:username) { |n| "student#{n}" }
    sequence(:name) { |n| "Student #{n}" }
    password { 'password123' }
    role { 'student' }

    after(:create) do |user, ctx|
      user.create_student_profile!(batch: ctx.batch || create(:batch), roll_number: ctx.roll_number || user.id.to_s)
      user.student_profile.batch_enrollments.create!(batch: user.student_profile.batch, started_on: Date.current)
    end
  end

  factory :teacher_user, class: 'User' do
    sequence(:username) { |n| "teacher#{n}" }
    sequence(:name) { |n| "Teacher #{n}" }
    password { 'password123' }
    role { 'teacher' }
  end

  factory :announcement do
    association :author, factory: %i[user admin]
    title { 'Holiday notice' }
    body { 'The centre is closed on Friday.' }
    audience { { 'all' => true } }
    published_at { 1.hour.ago }
  end

  factory :notification do
    user
    kind { 'exam_scheduled' }
    title { 'New exam scheduled' }
    body { 'Physics test on Monday.' }
  end

  factory :audit_log do
    association :actor, factory: %i[user admin]
    action { 'users.update' }
  end
end
