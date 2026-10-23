FactoryBot.define do
  factory :location do
    sequence(:name) { |n| "Location #{n}" }
    city { 'Pune' }
  end

  factory :grade do
    sequence(:level) { |n| ((n - 1) % 12) + 1 }
    name { "Class #{level}" }

    initialize_with { Grade.find_or_initialize_by(level: level) }
  end

  factory :course do
    location
    grade
  end

  factory :batch do
    course
    sequence(:name) { |n| "Batch #{n}" }
    academic_year { '2026-27' }
    batch_type { 'standard' }

    # A typed batch registers its type on the class, like an admin turning on batch types.
    before(:create) do |batch|
      course = batch.course
      next if course.allowed_batch_types.include?(batch.batch_type)

      course.update!(has_batch_types: true, batch_types: course.batch_types | [batch.batch_type])
    end
  end

  factory :user do
    sequence(:username) { |n| "user#{n}" }
    sequence(:name) { |n| "User #{n}" }
    password { 'password123' }
    role { 'student' }

    trait(:admin) { role { 'admin' } }
    trait(:teacher) { role { 'teacher' } }

    trait :student do
      role { 'student' }
      after(:create) do |user|
        user.create_student_profile!(batch: create(:batch), roll_number: user.id.to_s) unless user.student_profile
      end
    end
  end
end
