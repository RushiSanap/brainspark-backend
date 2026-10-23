FactoryBot.define do
  factory :subject do
    sequence(:name) { |n| "Subject #{n}" }

    # like a real subject: taught in Class 11, which starts with its default "General" section
    after(:create) do |subject|
      Taxonomy::Save.call(record: subject, attributes: {}, grade_ids: [create(:grade, level: 11).id]) if subject.subject_grades.none?
    end
  end

  factory :section do
    subject
    grade { subject.grades.first || association(:grade) }
    sequence(:name) { |n| "Section #{n}" }

    # a section lives in a class the subject is taught in
    before(:create) { |section| SubjectGrade.find_or_create_by!(subject: section.subject, grade: section.grade) }
  end

  factory :chapter do
    section
    sequence(:name) { |n| "Chapter #{n}" }
  end

  factory :topic do
    chapter
    sequence(:name) { |n| "Topic #{n}" }
  end

  factory :target_exam do
    sequence(:name) { |n| "Target #{n}" }
  end
end
