# rubocop:disable Rails/SkipsModelValidations, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe Monitoring::Board do
  let(:now) { Time.current.change(usec: 0) }
  let!(:world) { AnalyticsWorld.tiny(absent: 1, in_progress: 1, now: now) }
  let(:exam) { world.exam }
  let(:running) { world.in_progress_student }
  let!(:disconnected) do
    s = create(:an_student, name: 'Dropped Dee', batch: world.batch(:a))
    create(:an_exam_student, exam: exam, student: s)
    create(:an_attempt, exam: exam, student: s, status: 'in_progress', submitted_at: nil, started_at: now - 9.minutes,
                        effective_end_at: now + 51.minutes, last_heartbeat_at: now - 3.minutes, violation_count: 3, ip_address: '10.1.1.9',
                        user_agent: 'Firefox')
    s
  end
  let!(:paused) do
    s = create(:an_student, name: 'Paused Pat', batch: world.batch(:b))
    create(:an_exam_student, exam: exam, student: s)
    create(:an_attempt, exam: exam, student: s, status: 'paused', submitted_at: nil, started_at: now - 9.minutes,
                        paused_at: now - 2.minutes, pause_count: 2, effective_end_at: now + 51.minutes, last_heartbeat_at: now - 2.minutes)
    s
  end

  before do
    # The exam is live right now: started 10 minutes ago, 60 minute duration, hard end in 110 minutes.
    exam.update_columns(window_start_at: now - 10.minutes, window_end_at: now + 50.minutes, hard_login_at: now + 20.minutes,
                        hard_end_at: now + 110.minutes)
    world.exam_questions.each { |eq| eq.update_columns(exam_part_id: world.parts.first.id) }
    attempt = Attempt.find_by!(student: running)
    [world.eq(1), world.eq(2)].each { |eq| create(:an_response, attempt: attempt, exam_question: eq, selected_options: ['A']) }
    create(:an_response, attempt: attempt, exam_question: world.eq(3), selected_options: [], status: 'not_answered')
    create(:an_response, attempt: attempt, exam_question: world.eq(5), selected_options: [], numeric_value: 12.5)
    attempt.update!(current_exam_question_id: world.eq(4).id, violation_count: 1, pause_count: 0)
    world.eq(4).update_columns(exam_part_id: world.parts.last.id)
    attempt.update_columns(last_heartbeat_at: now - 4.seconds)
  end

  def board(**)
    described_class.call(exam: exam.reload, now: now, **)
  end

  def row(student) = board[:students].find { |r| r[:student][:id] == student.id }

  it 'derives every state and the totals' do
    data = board
    expect(data[:totals]).to eq('not_started' => 1, 'in_progress' => 1, 'paused' => 1, 'disconnected' => 1, 'submitted' => 9,
                                'auto_submitted' => 1, total: 14)
    expect(row(world.absent_students.first)[:state]).to eq('not_started')
    expect(row(running)[:state]).to eq('in_progress')
    expect(row(paused)[:state]).to eq('paused')
    expect(row(disconnected)[:state]).to eq('disconnected')
    expect(row(world.student(7))[:state]).to eq('auto_submitted')
    expect(row(world.student(1))[:state]).to eq('submitted')
  end

  it 'treats a heartbeat exactly at 2x the timeout as still connected' do
    Attempt.find_by!(student: disconnected).update!(last_heartbeat_at: now - 60.seconds)
    expect(row(disconnected)[:state]).to eq('in_progress')
    Attempt.find_by!(student: disconnected).update!(last_heartbeat_at: now - 61.seconds)
    expect(row(disconnected)[:state]).to eq('disconnected')
  end

  it 'honours the exam heartbeat timeout' do
    exam.update!(heartbeat_timeout_seconds: 120)
    expect(row(disconnected)[:state]).to eq('in_progress') # 3 minutes < 2 x 120 s
  end

  it 'reports progress, clock and device details' do
    r = row(running)
    expect(r).to include(answered: 3, total_questions: 5, violation_count: 1, pause_count: 0, attempt_number: 1)
    expect(r[:current_part]).to eq(id: world.parts.last.id, name: 'Chemistry')
    expect(r[:remaining_seconds]).to be_within(2).of(3000)
    expect(r[:last_heartbeat_at]).to eq((now - 4.seconds).iso8601)
    expect(r[:seconds_since_heartbeat]).to eq(4)
    expect(r[:ip_address]).to eq('10.0.0.1')
    expect(r[:student]).to include(name: 'Running Student')
    d = row(disconnected)
    expect(d).to include(violation_count: 3, ip_address: '10.1.1.9', user_agent: 'Firefox', answered: 0)
    expect(row(paused)).to include(pause_count: 2)
    absent = row(world.absent_students.first)
    expect(absent).to include(attempt_id: nil, answered: 0, remaining_seconds: nil, last_heartbeat_at: nil)
  end

  it 'gives finished attempts no remaining time' do
    expect(row(world.student(1))).to include(remaining_seconds: nil, answered: 5)
  end

  it 'filters by state, batch and location' do
    expect(board(state: 'disconnected')[:students].pluck(:state)).to eq(['disconnected'])
    expect(board(state: 'disconnected')[:totals]).to include(total: 14)
    batch_b = board(filters: Analytics::Filters.new(batch_id: world.batch(:b).id))
    expect(batch_b[:students].size).to eq(4)
    mumbai = board(filters: Analytics::Filters.new(location_id: world.locations[:mumbai].id))
    expect(mumbai[:totals][:total]).to eq(3)
    expect { board(state: 'napping') }.to raise_error(UnprocessableError)
  end

  it 'limits a teacher board to their batches' do
    data = board(batch_ids: [world.batch(:a).id])
    expect(data[:students].map { |r| r[:batch][:name] }.uniq).to eq(['Batch A'])
    expect(data[:totals][:total]).to eq(7)
  end

  it 'flags a pending retest' do
    ExamStudent.find_by!(student: world.student(2)).update!(retest_attempt_number: 2)
    expect(row(world.student(2))[:retest_pending]).to be(true)
    expect(row(world.student(1))[:retest_pending]).to be(false)
  end

  it 'uses a fixed number of queries whatever the roster size' do
    queries = []
    callback = lambda { |*, payload|
      queries << payload[:sql] unless payload[:name] == 'SCHEMA' || payload[:sql].match?(/\A(BEGIN|COMMIT|SAVEPOINT|RELEASE)/)
    }
    count = lambda do
      queries.clear
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { board }
      queries.size
    end
    small = count.call
    10.times do |i|
      s = create(:an_student, name: "Extra #{i}", batch: world.batch(:c))
      create(:an_exam_student, exam: exam, student: s)
      create(:an_attempt, exam: exam, student: s, status: 'in_progress', submitted_at: nil, last_heartbeat_at: now,
                          effective_end_at: now + 1.hour)
    end
    expect(count.call).to eq(small)
    expect(small).to be <= 6
  end
end
# rubocop:enable Rails/SkipsModelValidations, RSpec/MultipleMemoizedHelpers
