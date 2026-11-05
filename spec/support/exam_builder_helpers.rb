# rubocop:disable Layout/LineLength
# Helpers for the exam builder specs.
module ExamBuilderHelpers
  # Creates ready objective questions in `topic` quickly (bulk insert): bank(topic, easy: 5, hard: 3) -> [Question, ...]
  def bank(topic, answer_type: 'single', **counts)
    now = Time.current
    chapter = topic.chapter
    rows = counts.flat_map do |difficulty, n|
      Array.new(n) do
        { topic_id: topic.id, chapter_id: chapter.id, section_id: chapter.section_id, subject_id: chapter.section.subject_id, nature: 'objective',
          answer_type: answer_type, difficulty: difficulty.to_s, status: 'ready', ocr_status: 'done', code: "Q#{SecureRandom.alphanumeric(5).upcase}",
          created_at: now, updated_at: now }
      end
    end
    return [] if rows.empty?

    ids = Question.insert_all(rows, returning: %w[id]).rows.flatten # rubocop:disable Rails/SkipsModelValidations
    QuestionVersion.insert_all(ids.map do |id| # rubocop:disable Rails/SkipsModelValidations
      { question_id: id, version_number: 1, display_mode: 'text', question_text: "Question #{id}", correct_options: ['A'], option_count: 4,
        created_at: now, updated_at: now }
    end)
    Question.where(id: ids).update_all('current_version_id = (SELECT qv.id FROM question_versions qv WHERE qv.question_id = questions.id LIMIT 1)') # rubocop:disable Rails/SkipsModelValidations
    Question.where(id: ids).order(:id).to_a
  end

  # subject > section > chapters (each with topics) -> { subject:, section:, chapters: [chapter,...], topics: { chapter => [topics] } }
  def build_taxonomy(chapters: 2, topics_per_chapter: 2, subject: nil)
    subject ||= create(:subject)
    section = subject.sections.first
    chs = create_list(:chapter, chapters, section: section)
    topics = chs.index_with { |c| create_list(:topic, topics_per_chapter, chapter: c) }
    { subject: subject, section: section, chapters: chs, topics: topics }
  end

  def make_exam_ready(exam, student_count: 1)
    batch = create(:batch)
    students = create_list(:student_user, student_count, batch: batch)
    exam.assignments.create!(assignable_type: 'Batch', assignable_id: batch.id)
    [batch, students]
  end

  # A draft exam with one part and `count` manual questions, schedule and a batch assigned: ready to publish.
  def publishable_exam(creator: nil, count: 3, students: 2)
    exam = create(:xb_exam, :scheduled, creator: creator || create(:user, :admin), total_questions: count, marks_per_question: 4,
                                        total_marks: count * 4)
    subject = create(:subject)
    part = create(:xb_part, exam: exam, subject: subject, question_count: count, position: 0)
    topic = create(:topic, chapter: create(:chapter, section: subject.sections.first))
    create_list(:xb_question, count, topic: topic).each_with_index do |q, i|
      create(:xb_exam_question, exam: exam, exam_part: part, question: q, position: i + 1)
    end
    batch, roster = make_exam_ready(exam, student_count: students)
    { exam: exam, part: part, subject: subject, topic: topic, batch: batch, students: roster }
  end
end

RSpec.configure do |config|
  config.include ExamBuilderHelpers
end
# rubocop:enable Layout/LineLength
