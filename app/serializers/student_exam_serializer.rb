# An exam as shown on the student dashboard (and, with detail: true, on the instructions page). Never contains questions.
# object: Exam. options: exam_student:, attempt: (the student's latest attempt), result:, now:, detail: false
class StudentExamSerializer < BaseSerializer
  LEGEND = [
    { status: 'not_visited', label: 'Not visited', counted: false, color: 'white' },
    { status: 'not_answered', label: 'Visited, not answered', counted: false, color: 'red' },
    { status: 'answered', label: 'Answered and saved', counted: true, color: 'green' },
    { status: 'marked', label: 'Marked for review (no answer)', counted: false, color: 'purple' },
    { status: 'answered_marked', label: 'Answered and marked for review', counted: :per_exam, color: 'purple_tick' }
  ].freeze

  PARTIAL_RULE = 'Full marks for all correct options; +1 per correct option if no wrong option is chosen; ' \
                 'negative marks if any wrong option is chosen.'.freeze

  def as_json(*)
    data = list_payload
    data.merge!(detail_payload) if options[:detail]
    data
  end

  private

  def exam = object
  def roster = options[:exam_student]
  def attempt = options[:attempt]
  def now = @now ||= options[:now] || Time.current

  def eligibility
    @eligibility ||= Attempts::Eligibility.new(exam: exam, exam_student: roster, latest_attempt: attempt, now: now)
  end

  def list_payload # rubocop:disable Metrics/AbcSize
    block = eligibility.block
    window_start = exam.is_demo ? nil : eligibility.window_start_at
    {
      id: exam.id, title: exam.title, description: exam.description, category: exam.category, is_demo: exam.is_demo,
      subjects: subject_names, duration_minutes: exam.duration_minutes, total_marks: exam.total_marks.to_f,
      total_questions: exam.total_questions,
      window_start_at: time(window_start), window_end_at: time(exam.window_end_at),
      hard_login_at: time(exam.is_demo ? nil : eligibility.hard_login_at), hard_end_at: time(exam.is_demo ? nil : eligibility.hard_end_at),
      phase: phase(window_start), can_start: block.nil?,
      can_start_reason: block && { code: block.code, message: block.message },
      can_resume: eligibility.can_resume?, attempt_id: attempt&.id, attempt_status: attempt_status,
      result_status: result_status, result: result_payload,
      seconds_until_start: window_start ? [(window_start - now).ceil, 0].max : 0,
      server_now: time(now)
    }
  end

  def subject_names
    names = exam.parts.filter_map { |p| p.subject&.name }.uniq
    names.presence || exam.parts.map(&:name)
  end

  # upcoming | open | closed | cancelled, from this student's own times
  def phase(window_start)
    return 'cancelled' if exam.cancelled?
    return 'open' if exam.is_demo
    return 'draft' unless window_start
    return 'upcoming' if now < window_start

    eligibility.hard_end_at && now > eligibility.hard_end_at ? 'closed' : 'open'
  end

  def attempt_status
    return (absent? ? 'absent' : 'not_started') unless attempt
    return attempt.status if attempt.finished?
    return 'auto_submitted' unless eligibility.can_resume?

    Attempts::Clock.new(attempt, now: now).paused? ? 'paused' : 'in_progress'
  end

  def absent?
    return false if exam.is_demo || roster.nil?

    cutoff = eligibility.hard_login_at || eligibility.hard_end_at
    !cutoff.nil? && now > cutoff
  end

  def attempt_done?
    !attempt.nil? && (attempt.finished? || Attempts::Clock.new(attempt, now: now).expired?)
  end

  def result_status
    return nil if exam.is_demo || !attempt_done?

    exam.results_published? ? 'published' : 'awaiting'
  end

  def result_payload
    result = options[:result]
    return nil unless result && exam.results_published?

    visibility = Results::Visibility.new(exam)
    data = { score: result.score.to_f, max_score: result.max_score.to_f }
    if visibility.rank?
      data[:rank] = result.rank_overall
      data[:percentile] = result.percentile&.to_f
    end
    data
  end

  # --- instructions page ---

  def detail_payload
    {
      instructions: exam.instructions,
      practice_only: exam.is_demo,
      marking_scheme: marking_scheme,
      palette_legend: LEGEND.map { |l| l[:status] == 'answered_marked' ? l.merge(counted: exam.count_marked_answered) : l },
      navigation: navigation_rules,
      timer: { mode: exam.timer_mode, heartbeat_timeout_seconds: exam.heartbeat_timeout_seconds, max_pauses: exam.max_pauses,
               max_paused_seconds: exam.max_paused_seconds },
      parts: parts_payload,
      calculator: exam.calculator, scratchpad: exam.scratchpad,
      proctoring: { fullscreen_required: exam.fullscreen_required, tab_switch_limit: exam.tab_switch_limit,
                    auto_submit_on_violations: exam.auto_submit_on_violations, watermark: exam.watermark },
      my_schedule: my_schedule
    }
  end

  def marking_scheme
    {
      marks_per_question: exam.marks_per_question.to_f, negative_marking: exam.negative_marking,
      negative_marks: exam.negative_marking ? exam.negative_marks.to_f : 0.0,
      multiple_scheme: exam.multiple_scheme, numerical_negative: exam.numerical_negative,
      count_marked_answered: exam.count_marked_answered,
      multiple_partial_rule: exam.multiple_scheme_partial? ? PARTIAL_RULE : nil
    }
  end

  def navigation_rules
    {
      navigation: exam.navigation, allow_back: exam.allow_back, early_submit: exam.early_submit,
      early_submit_after_minutes: exam.early_submit_after_minutes, part_wise_timing: exam.part_wise_timing,
      part_switching: exam.part_switching, shuffle_questions: exam.shuffle_questions, shuffle_options: exam.shuffle_options
    }
  end

  def parts_payload
    rows = exam.exam_questions.reorder(nil).pluck(:exam_part_id, :marks, :negative_marks).group_by(&:first)
    exam.parts.map do |part|
      marks = rows.fetch(part.id, [])
      { id: part.id, name: part.name, subject: part.subject&.name, question_count: marks.size,
        duration_minutes: exam.part_wise_timing ? part.duration_minutes : nil, shares_timer: exam.part_wise_timing && part.shares_timer,
        marks: marks.map { |r| r[1].to_f }.uniq.sort, negative_marks: effective_negatives(marks) }
    end
  end

  # Same rule as Evaluation::Scorer: the question's own negative marks, else the exam-wide value.
  def effective_negatives(marks)
    return [0.0] unless exam.negative_marking

    marks.map { |r| r[2].to_f.positive? ? r[2].to_f : exam.negative_marks.to_f }.uniq.sort
  end

  # The end time this student would actually get (or already has).
  def my_schedule
    return open_attempt_schedule if eligibility.can_resume?

    starts = [now, eligibility.window_start_at || now].max
    base, extra = eligibility.full_seconds
    ends = eligibility.effective_end_if_started(starts)
    schedule(starts, ends, base + extra)
  end

  def open_attempt_schedule
    base = attempt.base_duration_seconds
    extra = attempt.extra_seconds
    schedule(attempt.started_at, attempt.effective_end_at, base + extra + attempt.total_paused_seconds)
  end

  def schedule(starts, ends, full_seconds)
    shortened = ends < starts + full_seconds
    {
      starts_at: time(starts), ends_at: time(ends), duration_minutes: exam.duration_minutes,
      extra_minutes: (eligibility.full_seconds.last / 60.0).round(1), full_minutes: (full_seconds / 60.0).round(1),
      actual_minutes: ((ends - starts) / 60.0).round(1),
      shortened: shortened, shortened_minutes: shortened ? ((starts + full_seconds - ends) / 60.0).round : 0
    }
  end
end
