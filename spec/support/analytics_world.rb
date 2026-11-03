# rubocop:disable Metrics/ParameterLists, Metrics/AbcSize, Layout/LineLength, Rails/SkipsModelValidations
# Seeds a complete, deterministic exam world for the analytics specs: 2 locations, 3 batches, an exam with two parts,
# students with submitted attempts, responses and results written directly (the evaluation engine is never run).
#
# Outcome codes per question: C correct (+4), W wrong (-1), U unattempted (0). Question keys: Q1 A, Q2 B, Q3 C, Q4 D,
# Q5 numerical 42 (a wrong numerical answer is 41).
require_relative 'teaching_helpers'

class AnalyticsWorld
  include TeachingHelpers

  KEYS = %w[A B C D].freeze
  BATCH_KEYS = %i[a b c].freeze
  MARKS = { 'C' => 4, 'W' => -1, 'U' => 0 }.freeze
  OUTCOME = { 'C' => 'correct', 'W' => 'wrong', 'U' => 'unattempted' }.freeze
  TIME = { 'C' => 30, 'W' => 90, 'U' => 10 }.freeze

  # The tiny data set whose statistics are worked out by hand in spec/services/analytics/exam_breakdown_spec.rb
  TINY = {
    1 => %w[C C C W C], 2 => %w[C C C W C], 3 => %w[C C W U U], 4 => %w[C C U W U], 5 => %w[C W W C C],
    6 => %w[C W U C U], 7 => %w[W C W C U], 8 => %w[W W U C U], 9 => %w[U U W C W], 10 => %w[U W W C C]
  }.freeze
  TINY_BATCH = { 1 => :a, 2 => :a, 3 => :a, 4 => :a, 5 => :b, 6 => :b, 7 => :b, 8 => :c, 9 => :c, 10 => :c }.freeze

  attr_reader :outcomes, :admin, :teacher, :other_teacher, :exam, :parts, :exam_questions, :students, :batches, :locations, :attempts, :results,
              :absent_students, :in_progress_student, :now

  def self.tiny(**)
    new(outcomes: TINY, batch_of: TINY_BATCH, **).build
  end

  # ~30 students in 3 batches, 10 questions, pseudo-random but fully reproducible outcomes.
  def self.large(**)
    rng = Random.new(2026)
    outcomes = {}
    batch_of = {}
    (1..30).each do |i|
      ability = 0.25 + (i / 40.0)
      outcomes[i] = Array.new(10) do |q|
        roll = rng.rand
        hard = 0.1 + ((q % 5) * 0.1)
        if roll < ability - hard + 0.2 then 'C'
        elsif roll < 0.9 then 'W'
        else 'U'
        end
      end
      batch_of[i] = BATCH_KEYS[(i - 1) % 3]
    end
    new(outcomes: outcomes, batch_of: batch_of, **).build
  end

  def initialize(outcomes:, batch_of:, absent: 0, in_progress: 0, auto_submitted: [7], now: Time.current)
    @outcomes = outcomes
    @batch_of = batch_of
    @absent_count = absent
    @in_progress_count = in_progress
    @auto_submitted = auto_submitted
    @now = now
  end

  # The C/W/U codes a student was seeded with (for independent expectations in specs).
  def self.outcomes_for(world, number) = world.outcomes.fetch(number)

  def student(number) = @students.fetch(number)
  def result_of(number) = @results.fetch(number)
  def attempt_of(number) = @attempts.fetch(number)
  def eq(number) = @exam_questions.fetch(number - 1)
  def batch(key) = @batches.fetch(key)

  def build
    build_organisation
    build_exam
    build_students
    build_attempts
    self
  end

  # Adds another exam on the same students: `roster` = student numbers on the roster, `outcomes` = { number => %w[C W ...] }
  # for the students who attempted it. All questions are single-answer (key A) in the given (default: first) topic.
  def add_exam(title:, creator:, days_ago:, roster:, outcomes:, topic: nil)
    topic ||= @exam_questions.first.question.topic
    count = outcomes.values.first.size
    start = @now - days_ago.days
    exam = create(:an_exam, creator: creator, title: title, window_start_at: start, window_end_at: start + 1.hour,
                            hard_login_at: start + 30.minutes, hard_end_at: start + 2.hours, total_marks: count * 4, total_questions: count)
    part = create(:an_part, exam: exam, name: 'Part 1')
    eqs = Array.new(count) do |i|
      q = create(:an_question_record, topic: topic, key: 'A')
      create(:an_exam_question, exam: exam, exam_part: part, question: q, question_version: q.current_version, position: i + 1)
    end
    roster.each { |n| create(:an_exam_student, exam: exam, student: @students.fetch(n)) }
    outcomes.each { |n, codes| add_attempt(exam, eqs, n, codes) }
    exam
  end

  private

  def build_organisation
    @admin = create(:user, :admin, name: 'Admin One')
    @teacher = create(:user, :teacher, name: 'Teacher One')
    @other_teacher = create(:user, :teacher, name: 'Teacher Two')
    grade = create(:grade, level: 12)
    pune = create(:location, name: 'Pune')
    mumbai = create(:location, name: 'Mumbai')
    @locations = { pune: pune, mumbai: mumbai }
    pune_course = create(:course, location: pune, grade: grade, name: 'NEET Pune')
    mumbai_course = create(:course, location: mumbai, grade: grade, name: 'NEET Mumbai')
    @batches = {
      a: create(:batch, course: pune_course, name: 'Batch A', batch_type: 'regular'),
      b: create(:batch, course: pune_course, name: 'Batch B', batch_type: 'integrated'),
      c: create(:batch, course: mumbai_course, name: 'Batch C', batch_type: 'standard')
    }
    assign_teacher(@teacher, @batches[:a])
  end

  def build_exam
    taxonomy = build_taxonomy
    @exam = create(:an_exam, creator: @teacher, title: 'NEET Mock 11', total_questions: question_count, total_marks: question_count * 4,
                             window_start_at: @now - 2.days, window_end_at: @now - 2.days + 1.hour, hard_login_at: @now - 2.days + 30.minutes,
                             hard_end_at: @now - 2.days + 2.hours)
    @parts = [create(:an_part, exam: @exam, name: 'Physics', position: 1), create(:an_part, exam: @exam, name: 'Chemistry', position: 2)]
    @exam_questions = Array.new(question_count) do |i|
      topic = taxonomy.fetch(i % 5)
      answer_type = i == 4 ? 'numerical' : 'single'
      question = create(:an_question_record, topic: topic, answer_type: answer_type, key: KEYS[i % 4],
                                             difficulty: %w[easy medium hard][i % 3])
      numeric = answer_type == 'numerical' ? { numeric_answer: 42 } : {}
      question.current_version.update!(numeric) if numeric.any?
      part = @parts[i < (question_count / 2.0).ceil ? 0 : 1]
      create(:an_exam_question, exam: @exam, exam_part: part, question: question, question_version: question.current_version,
                                position: i + 1)
    end
  end

  def question_count = @outcomes.values.first.size

  def build_taxonomy
    physics = create(:subject, name: 'Physics')
    chemistry = create(:subject, name: 'Chemistry')
    pairs = [[physics, 'Kinematics', 'Velocity'], [physics, 'Kinematics', 'Acceleration'], [physics, 'Optics', 'Lenses'],
             [chemistry, 'Organic', 'Alkanes'], [chemistry, 'Organic', 'Alkenes']]
    chapters = {}
    pairs.map do |subject, chapter_name, topic_name|
      section = Section.find_or_create_by!(subject: subject, name: 'General')
      chapter = (chapters[[subject.id, chapter_name]] ||= create(:chapter, section: section, name: chapter_name))
      create(:topic, chapter: chapter, name: topic_name)
    end
  end

  def build_students
    @students = {}
    @outcomes.each_key do |n|
      @students[n] =
        create(:an_student, name: "Student #{n}", username: "student#{n}", batch: @batches.fetch(@batch_of.fetch(n)),
                            roll: format('R%03d', n))
      create(:an_exam_student, exam: @exam, student: @students[n])
    end
    @absent_students = Array.new(@absent_count) do |i|
      s = create(:an_student, name: "Absent #{i + 1}", username: "absent#{i + 1}", batch: @batches[:a])
      create(:an_exam_student, exam: @exam, student: s)
      s
    end
    @in_progress_student = nil
    return unless @in_progress_count.positive?

    @in_progress_student = create(:an_student, name: 'Running Student', username: 'running', batch: @batches[:a])
    create(:an_exam_student, exam: @exam, student: @in_progress_student)
  end

  def build_attempts
    @attempts = {}
    @results = {}
    scores = @outcomes.transform_values { |codes| codes.sum { |c| MARKS.fetch(c) } }
    ranks = ranking(scores)
    @outcomes.each do |n, codes|
      status = @auto_submitted.include?(n) ? 'auto_submitted' : 'submitted'
      attempt = create(:an_attempt, exam: @exam, student: @students[n], status: status,
                                    submit_reason: status == 'submitted' ? 'student' : 'timeout')
      @attempts[n] = attempt
      insert_responses(attempt, n, codes)
      @results[n] = create_result(attempt, n, codes, scores[n], ranks)
    end
    return unless @in_progress_student

    create(:an_attempt, exam: @exam, student: @in_progress_student, status: 'in_progress', submitted_at: nil, started_at: @now - 10.minutes,
                        effective_end_at: @now + 50.minutes, last_heartbeat_at: @now - 5.seconds)
  end

  def insert_responses(attempt, number, codes)
    rows = codes.each_with_index.map do |code, i|
      numeric = i == 4
      {
        attempt_id: attempt.id, exam_question_id: @exam_questions[i].id, status: code == 'U' ? 'not_answered' : 'answered',
        selected_options: option_for(code, i, number, numeric), numeric_value: numeric ? numeric_for(code) : nil,
        outcome: OUTCOME.fetch(code), marks_awarded: MARKS.fetch(code), time_spent_seconds: TIME.fetch(code)
      }
    end
    Response.insert_all!(rows)
  end

  def option_for(code, index, number, numeric)
    return [] if numeric || code == 'U'

    key = KEYS[index % 4]
    code == 'C' ? [key] : [(KEYS - [key]).fetch(number % 3)]
  end

  def numeric_for(code)
    { 'C' => 42, 'W' => 41, 'U' => nil }.fetch(code)
  end

  def create_result(attempt, number, codes, score, ranks)
    correct = codes.count('C')
    wrong = codes.count('W')
    batch = @batches.fetch(@batch_of.fetch(number))
    create(:an_result, attempt: attempt, exam: @exam, student: attempt.student, batch: batch, location: batch.course.location,
                       score: score, max_score: question_count * 4, correct_count: correct, wrong_count: wrong,
                       unattempted_count: codes.count('U'), accuracy: (correct + wrong).zero? ? nil : (correct * 100.0 / (correct + wrong)).round(2),
                       time_taken_seconds: (30 + number) * 60, rank_overall: ranks[:overall][number], rank_location: ranks[:location][number],
                       rank_batch: ranks[:batch][number], percentile: ((@outcomes.size - ranks[:overall][number]) * 100.0 / @outcomes.size).round(2),
                       evaluated_at: @now)
  end

  # Competition ranking (ties share a rank, the next rank is skipped).
  def ranking(scores)
    {
      overall: rank_by(scores.keys, scores),
      location: group_rank(scores) { |n| @batches[@batch_of[n]].course.location_id },
      batch: group_rank(scores) { |n| @batch_of[n] }
    }
  end

  def rank_by(numbers, scores)
    numbers.index_with { |n| 1 + scores.values_at(*numbers).count { |s| s > scores[n] } }
  end

  def group_rank(scores, &)
    scores.keys.group_by(&).values.reduce({}) { |acc, numbers| acc.merge(rank_by(numbers, scores)) }
  end

  def add_attempt(exam, eqs, number, codes)
    attempt = create(:an_attempt, exam: exam, student: @students.fetch(number))
    rows = codes.each_with_index.map do |code, i|
      { attempt_id: attempt.id, exam_question_id: eqs[i].id, status: code == 'U' ? 'not_answered' : 'answered',
        selected_options: if code == 'U'
                            []
                          else
                            [code == 'C' ? 'A' : 'B']
                          end, outcome: OUTCOME.fetch(code), marks_awarded: MARKS.fetch(code),
        time_spent_seconds: TIME.fetch(code) }
    end
    Response.insert_all!(rows)
    batch = @batches.fetch(@batch_of.fetch(number))
    correct = codes.count('C')
    wrong = codes.count('W')
    create(:an_result, attempt: attempt, exam: exam, student: attempt.student, batch: batch, location: batch.course.location,
                       score: codes.sum { |c| MARKS.fetch(c) }, max_score: codes.size * 4, correct_count: correct, wrong_count: wrong,
                       unattempted_count: codes.count('U'), accuracy: (correct + wrong).zero? ? nil : (correct * 100.0 / (correct + wrong)).round(2),
                       time_taken_seconds: 1800, rank_overall: 1, rank_location: 1, rank_batch: 1, percentile: 50, evaluated_at: @now)
  end

  def create(*, **)
    FactoryBot.create(*, **)
  end
end
# rubocop:enable Metrics/ParameterLists, Metrics/AbcSize, Layout/LineLength, Rails/SkipsModelValidations
