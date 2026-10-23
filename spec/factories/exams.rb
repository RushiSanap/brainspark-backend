# rubocop:disable Layout/LineLength
# Factories for the exam builder area (prefix xb_ avoids clashing with other areas).
FactoryBot.define do
  # A ready, objective question with a current version and no images (fast to create in bulk).
  factory :xb_question, class: 'Question' do
    topic
    nature { 'objective' }
    answer_type { 'single' }
    difficulty { 'medium' }
    status { 'ready' }

    transient do
      correct_options { ['A'] }
    end

    trait(:easy) { difficulty { 'easy' } }
    trait(:hard) { difficulty { 'hard' } }
    trait(:multiple) do
      answer_type { 'multiple' }
      correct_options { %w[A C] }
    end
    trait(:numerical) { answer_type { 'numerical' } }
    trait(:subjective) do
      nature { 'subjective' }
      answer_type { 'subjective' }
    end
    trait(:draft) { status { 'draft' } }

    after(:create) do |question, ev|
      version = QuestionVersion.create!(question: question, version_number: 1, display_mode: 'text', question_text: "Question #{question.id}",
                                        correct_options: question.answer_type_numerical? ? [] : ev.correct_options,
                                        numeric_answer: (BigDecimal('42') if question.answer_type_numerical?), option_count: 4)
      question.update_columns(current_version_id: version.id) # rubocop:disable Rails/SkipsModelValidations
      question.reload
    end
  end

  factory :xb_exam, class: 'Exam' do
    association :creator, factory: %i[user admin]
    sequence(:title) { |n| "Mock Test #{n}" }
    category { 'full_mock' }
    duration_minutes { 60 }
    marks_per_question { 4 }

    trait :scheduled do
      window_start_at { 2.days.from_now.change(usec: 0) }
      window_end_at { window_start_at + 60.minutes }
      hard_login_at { window_start_at + 30.minutes }
      hard_end_at { window_start_at + 75.minutes }
    end

    trait :single_subject do
      category { 'subject_test' }
    end
  end

  factory :xb_part, class: 'ExamPart' do
    association :exam, factory: :xb_exam
    sequence(:name) { |n| "Part #{n}" }
    question_count { 10 }
    sequence(:position) { |n| n }
  end

  factory :xb_exam_question, class: 'ExamQuestion' do
    association :exam, factory: :xb_exam
    exam_part { association :xb_part, exam: exam }
    question { association :xb_question }
    question_version_id { question.current_version_id }
    sequence(:position) { |n| n }
    marks { 4 }
    source { 'manual' }
  end

  factory :xb_exam_template, class: 'ExamTemplate' do
    sequence(:name) { |n| "Template #{n}" }
    config { { 'category' => 'full_mock', 'total_questions' => 10, 'marks_per_question' => 4, 'duration_minutes' => 30, 'parts' => [] } }
  end
end
# rubocop:enable Layout/LineLength
