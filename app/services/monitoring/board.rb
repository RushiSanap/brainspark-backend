module Monitoring
  # Live monitoring board: every rostered student with their state, progress and clock.
  #
  #   state: not_started | in_progress | paused | disconnected | submitted | auto_submitted
  #   disconnected = open (in_progress) attempt whose last heartbeat is older than 2 x heartbeat_timeout_seconds.
  #
  # One query for the roster (latest attempt, answered count and current part joined in) and one for the Attempt records
  # needed by Attempts::Clock, whatever the number of students.
  class Board < BaseService
    STATES = %w[not_started in_progress paused disconnected submitted auto_submitted].freeze
    DISCONNECT_FACTOR = 2
    OPEN_STATUSES = %w[in_progress paused].freeze
    EXTRA_JOINS = <<~SQL.squish.freeze
      LEFT JOIN LATERAL (
        SELECT COUNT(*) AS n FROM responses rr
        WHERE rr.attempt_id = la.id AND (cardinality(rr.selected_options) > 0 OR rr.numeric_value IS NOT NULL)
      ) ans ON TRUE
      LEFT JOIN exam_questions ceq ON ceq.id = la.current_exam_question_id
      LEFT JOIN exam_parts cpart ON cpart.id = ceq.exam_part_id
    SQL
    SELECT = <<~SQL.squish.freeze
      exam_students.id, exam_students.student_id, exam_students.compensatory_minutes, exam_students.allow_past_hard_end,
      exam_students.retest_attempt_number,
      u.name AS student_name, u.username AS student_username, sp.roll_number AS roll_number,
      b.id AS eff_batch_id, b.name AS batch_name, l.name AS location_name,
      la.id AS attempt_id, la.attempt_number AS attempt_number, la.status AS attempt_status, la.started_at AS attempt_started_at,
      la.submitted_at AS attempt_submitted_at, la.last_heartbeat_at AS last_heartbeat_at, la.ip_address AS attempt_ip,
      la.user_agent AS attempt_user_agent, la.violation_count AS violation_count, la.pause_count AS pause_count,
      la.extra_seconds AS extra_seconds, la.effective_end_at AS effective_end_at,
      COALESCE(ans.n, 0) AS answered_count, cpart.id AS current_part_id, cpart.name AS current_part_name
    SQL

    def initialize(exam:, filters: Analytics::Filters.new, batch_ids: nil, state: nil, student_id: nil, now: Time.current) # rubocop:disable Metrics/ParameterLists
      super()
      @exam = exam
      @student_id = student_id
      @filters = filters
      @batch_ids = batch_ids
      @state = state.presence
      @now = now
      raise UnprocessableError, "state must be one of #{STATES.join(', ')}" if @state && STATES.exclude?(@state)
    end

    def call
      rel = Analytics::Roster.new(exam: @exam, filters: @filters, batch_ids: @batch_ids).relation
      rel = rel.where(student_id: @student_id) if @student_id
      rows = rel.joins(EXTRA_JOINS).select(Arel.sql(SELECT)).order(Arel.sql('u.name ASC, exam_students.id ASC')).to_a
      attempts = open_attempts(rows)
      total = @exam.exam_questions.count
      entries = rows.map { |row| entry(row, attempts[row[:attempt_id]], total) }
      totals = STATES.index_with { |s| entries.count { |e| e[:state] == s } }.merge(total: entries.size)
      entries = entries.select { |e| e[:state] == @state } if @state
      { exam: exam_payload(total), server_time: @now.iso8601, totals: totals, students: entries }
    end

    # Computes the state of a roster row (also used by the single-student actions).
    def self.state_for(row, exam, now)
      return 'not_started' unless row[:attempt_id]
      return row[:attempt_status] if %w[submitted auto_submitted paused].include?(row[:attempt_status])

      beat = row[:last_heartbeat_at] || row[:attempt_started_at]
      beat < now - (DISCONNECT_FACTOR * exam.heartbeat_timeout_seconds) ? 'disconnected' : 'in_progress'
    end

    private

    def exam_payload(total)
      { id: @exam.id, title: @exam.title, phase: @exam.phase(@now), total_questions: total,
        heartbeat_timeout_seconds: @exam.heartbeat_timeout_seconds, timer_mode: @exam.timer_mode }
    end

    def open_attempts(rows)
      ids = rows.select { |r| OPEN_STATUSES.include?(r[:attempt_status]) }.pluck(:attempt_id)
      return {} if ids.empty?

      attempts = Attempt.where(id: ids).index_by(&:id)
      attempts.each_value { |a| a.association(:exam).target = @exam }
      @roster_entries = ExamStudent.where(exam_id: @exam.id, student_id: attempts.values.map(&:student_id)).index_by(&:student_id)
      @roster_entries.each_value { |es| es.association(:exam).target = @exam }
      attempts
    end

    # Attempts::Clock looks the student's ExamStudent row up lazily (one query per attempt); hand it the preloaded row.
    def clock_for(attempt)
      clock = Attempts::Clock.new(attempt, now: @now)
      clock.instance_variable_set(:@exam_student, @roster_entries[attempt.student_id]) if @roster_entries&.key?(attempt.student_id)
      clock
    end

    def entry(row, attempt, total)
      state = self.class.state_for(row, @exam, @now)
      remaining = attempt ? clock_for(attempt).remaining_seconds : nil
      MonitorRowSerializer.new(row, state: state, remaining_seconds: remaining, total_questions: total, now: @now).as_json
    end
  end
end
