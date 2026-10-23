# rubocop:disable Layout/LineLength, RSpec/MultipleMemoizedHelpers, Style/MultilineBlockChain
require 'rails_helper'

RSpec.describe Evaluation::EvaluateAttempt do
  let(:topic_a) { create(:topic) }
  let(:topic_b) { create(:topic) }
  let(:parts) do
    [{ name: 'Physics', questions: [{ type: 'single', key: ['A'], topic: topic_a }, { type: 'single', key: ['B'], topic: topic_a },
                                    { type: 'multiple', key: %w[A B], topic: topic_b }] },
     { name: 'Maths', questions: [{ type: 'numerical', answer: 7, topic: topic_b }, { type: 'single', key: ['C'], topic: topic_b }] }]
  end
  let(:exam) { build_engine_exam(parts: parts, negative_marking: true, negative_marks: 1, multiple_scheme: 'partial') }
  let(:eqs) { exam.exam_questions.order(:position).to_a }
  let(:student) { create(:eng_student) }
  # q1 right, q2 wrong, q3 partial (A only), q4 right (numeric), q5 skipped
  let(:attempt) do
    submit_with!(exam, student, { eqs[0] => ['A'], eqs[1] => ['D'], eqs[2] => ['A'], eqs[3] => 7 })
  end
  let(:result) { attempt.result }

  before do
    exam.exam_questions.each { |e| e.update!(negative_marks: 1) }
    roster!(exam, student)
  end

  it 'writes outcomes and marks per response' do
    attempt
    outcomes = attempt.responses.includes(:exam_question).sort_by do |r|
      r.exam_question.position
    end.map { |r| [r.outcome, r.marks_awarded.to_f] }
    expect(outcomes).to eq([['correct', 4.0], ['wrong', -1.0], ['partial', 1.0], ['correct', 4.0], ['unattempted', 0.0]])
  end

  it 'summarises the attempt in the result' do
    expect(result).to have_attributes(score: 8, max_score: 20, correct_count: 2, wrong_count: 1, partial_count: 1, unattempted_count: 1)
    expect(result.accuracy.to_f).to eq(50.0) # 2 correct of 4 attempted
    expect(result.time_taken_seconds).to eq(30 * 60)
    expect(result.evaluation_version).to eq(1)
    expect(result.evaluated_at).to be_present
  end

  it 'snapshots batch and location of the student' do
    batch = student.student_profile.batch
    expect(result).to have_attributes(batch_id: batch.id, location_id: batch.course.location_id)
  end

  it 'builds a breakdown by part, section, chapter and topic' do
    parts = result.breakdown['parts']
    expect(parts.pluck('name')).to eq(%w[Physics Maths])
    physics = parts.first
    expect(physics).to include('questions' => 3, 'correct' => 1, 'wrong' => 1, 'partial' => 1, 'unattempted' => 0, 'score' => 4.0,
                               'max_score' => 12.0)
    expect(physics['accuracy']).to eq(33.33)
    expect(physics['avg_time_seconds']).to eq(30.0)
    expect(result.breakdown.keys).to match_array(%w[parts sections chapters topics])
    topics = result.breakdown['topics'].index_by { |t| t['id'] }
    expect(topics[topic_a.id]).to include('correct' => 1, 'wrong' => 1, 'score' => 3.0, 'chapter_id' => topic_a.chapter_id)
    expect(topics[topic_b.id]).to include('correct' => 1, 'partial' => 1, 'unattempted' => 1)
  end

  it 'counts question statistics once and corrects them on re-evaluation' do
    attempt
    stats = eqs.map { |e| e.question.reload.slice(:attempt_count, :correct_count).symbolize_keys }
    expect(stats).to eq([{ attempt_count: 1, correct_count: 1 }, { attempt_count: 1, correct_count: 0 }, { attempt_count: 1, correct_count: 0 },
                         { attempt_count: 1, correct_count: 1 }, { attempt_count: 0, correct_count: 0 }])

    2.times { described_class.call(attempt: attempt.reload) }
    expect(eqs[0].question.reload).to have_attributes(attempt_count: 1, correct_count: 1)

    # the answer key of Q2 is changed to D: the wrong answer becomes right
    eqs[1].update!(key_override: { 'correct_options' => ['D'] })
    Evaluation::ReevaluateExam.call(exam: exam)
    expect(eqs[1].question.reload).to have_attributes(attempt_count: 1, correct_count: 1)
    expect(attempt.result.reload).to have_attributes(score: 13, correct_count: 3, wrong_count: 0, evaluation_version: 2)
  end

  it 'adjusts statistics when a question is later dropped' do
    attempt
    eqs[1].update!(dropped_mode: 'excluded')
    Evaluation::ReevaluateExam.call(exam: exam)
    expect(eqs[1].question.reload).to have_attributes(attempt_count: 0, correct_count: 0)
    expect(attempt.result.reload).to have_attributes(max_score: 16, score: 9, wrong_count: 0)
    expect(attempt.responses.find_by(exam_question_id: eqs[1].id).outcome).to eq('dropped')
  end

  it 'gives full marks to everybody for a full_marks drop and counts it in the max score' do
    attempt
    eqs[4].update!(dropped_mode: 'full_marks')
    Evaluation::ReevaluateExam.call(exam: exam)
    expect(attempt.result.reload).to have_attributes(score: 12, max_score: 20, unattempted_count: 0)
  end

  it 'does not evaluate unfinished attempts' do
    open = start_attempt!(exam, create(:eng_student).tap { |s| roster!(exam, s) })
    expect(described_class.call(attempt: open)).to be_nil
  end

  it 'does not evaluate demo exams' do
    demo = build_engine_exam(is_demo: true, window_start_at: nil, window_end_at: nil, hard_login_at: nil, hard_end_at: nil)
    demo_attempt = start_attempt!(demo, student)
    demo_attempt.update_columns(status: 'submitted', submitted_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    expect(described_class.call(attempt: demo_attempt)).to be_nil
    expect(Evaluation::ReevaluateExam.call(exam: demo)).to eq(0)
  end

  it 'keeps the original batch snapshot when the student later moves' do
    attempt
    snapshot = result.batch_id
    student.student_profile.update!(batch: create(:batch))
    Evaluation::ReevaluateExam.call(exam: exam)
    expect(result.reload.batch_id).to eq(snapshot)
  end
end
# rubocop:enable Layout/LineLength, RSpec/MultipleMemoizedHelpers, Style/MultilineBlockChain
