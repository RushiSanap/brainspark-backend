FactoryBot.define do
  factory :question_version do
    question
    version_number { 1 }
    display_mode { 'image' }
    option_mode { 'in_image' }
    option_count { 4 }
    correct_options { ['A'] }
    question_text { 'What is the powerhouse of the cell?' }
  end

  factory :question do
    topic
    nature { 'objective' }
    answer_type { 'single' }
    difficulty { 'medium' }
    status { 'draft' }

    transient do
      correct_options { ['A'] }
      question_text { 'What is the powerhouse of the cell?' }
      option_count { 4 }
      with_image { false }
      target_exam { nil }
    end

    trait :ready do
      status { 'ready' }
      with_image { true }
    end

    trait :multiple do
      answer_type { 'multiple' }
      correct_options { %w[A C] }
    end

    trait :numerical do
      answer_type { 'numerical' }
    end

    trait :subjective do
      nature { 'subjective' }
      answer_type { 'subjective' }
    end

    # Creates version #1 and points current_version_id at it (what Questions::Create does in the app).
    after(:create) do |question, ev|
      next if question.current_version_id

      numerical = question.answer_type_numerical?
      version = QuestionVersion.create!(question: question, version_number: 1, correct_options: numerical ? [] : ev.correct_options,
                                        numeric_answer: (BigDecimal('42') if numerical),
                                        question_text: ev.question_text, option_count: ev.option_count)
      if ev.with_image
        png = Base64.decode64('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==')
        version.question_image.attach(io: StringIO.new(png), filename: 'q.png', content_type: 'image/png')
        version.original_image.attach(io: StringIO.new(png), filename: 'q.png', content_type: 'image/png')
      end
      question.update_columns(current_version_id: version.id) # rubocop:disable Rails/SkipsModelValidations
      question.target_exams << (ev.target_exam || create(:target_exam)) if question.ready? && question.target_exams.empty?
      question.reload
    end
  end
end
