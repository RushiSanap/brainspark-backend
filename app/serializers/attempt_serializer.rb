# The full attempt payload the exam screen is built from (returned by start / show / resume).
# object: Attempt (already refreshed). options: now:, include_questions: (default true), question_ids: [exam_question ids],
#   resume: Attempts::Resume::Result (adds resume info), resumed: true|false (start only)
# Answer keys and solutions are NEVER included. Questions are hidden once the attempt is finished or while it is paused.
class AttemptSerializer < BaseSerializer
  WARNING_THRESHOLDS = [600, 300].freeze
  PALETTE_STATUSES = %w[not_visited not_answered answered marked answered_marked].freeze

  def self.response_json(response)
    {
      exam_question_id: response.exam_question_id,
      status: response.status,
      selected_options: response.selected_options,
      numeric_value: response.numeric_value&.to_f,
      time_spent_seconds: response.time_spent_seconds,
      client_seq: response.client_seq
    }
  end

  def as_json(*) # rubocop:disable Metrics/AbcSize
    data = state.merge(
      exam: exam_settings,
      student: { name: attempt.student.name, roll_number: attempt.student.student_profile&.roll_number },
      parts: parts_payload,
      current_exam_question_id: attempt.current_exam_question_id,
      palette: palette,
      violations: { count: attempt.violation_count, limit: exam.tab_switch_limit, auto_submit: exam.auto_submit_on_violations }
    )
    data[:questions] = show_questions? ? questions_payload : []
    data[:questions_hidden] = !show_questions?
    data[:resumed] = options[:resumed] unless options[:resumed].nil?
    data[:resume] = resume_info if options[:resume]
    data
  end

  private

  def attempt = object
  def exam = @exam ||= attempt.exam
  def now = @now ||= options[:now] || Time.current
  def clock = @clock ||= Attempts::Clock.new(attempt, now: now)
  def rules = @rules ||= Attempts::Rules.new(attempt, clock)
  def timing = @timing ||= Attempts::PartTiming.new(attempt, clock)

  def show_questions?
    return false if options[:include_questions] == false

    attempt.in_progress? && !clock.paused?
  end

  def state
    {
      id: attempt.id, exam_id: attempt.exam_id, attempt_number: attempt.attempt_number,
      status: clock.paused? ? 'paused' : attempt.status,
      started_at: time(attempt.started_at), effective_end_at: time(attempt.effective_end_at),
      submitted_at: time(attempt.submitted_at), submit_reason: attempt.submit_reason,
      remaining_seconds: clock.remaining_seconds, server_now: time(now),
      hard_end_at: time(clock.hard_end_at),
      paused: pause_info
    }
  end

  def pause_info
    paused = clock.paused?
    {
      is_paused: paused, paused_at: paused ? time(clock.paused_reference) : nil, can_resume: paused && !clock.hard_ended?,
      pause_count: attempt.pause_count, total_paused_seconds: attempt.total_paused_seconds,
      max_pauses: exam.max_pauses, max_paused_seconds: exam.max_paused_seconds, pausing_allowed: clock.pausing_allowed?
    }
  end

  def exam_settings # rubocop:disable Metrics/AbcSize
    {
      id: exam.id, title: exam.title, is_demo: exam.is_demo, duration_minutes: exam.duration_minutes, total_marks: exam.total_marks.to_f,
      total_questions: attempt.question_order.size,
      navigation: exam.navigation, allow_back: exam.allow_back,
      early_submit: exam.early_submit, early_submit_after_minutes: exam.early_submit_after_minutes,
      can_submit_now: rules.can_submit_now?, submit_allowed_at: time(rules.submit_allowed_at),
      part_wise_timing: exam.part_wise_timing, part_switching: exam.part_switching,
      timer_mode: exam.timer_mode, heartbeat_timeout_seconds: exam.heartbeat_timeout_seconds,
      heartbeat_interval_seconds: [exam.heartbeat_timeout_seconds / 3, 5].max,
      warning_thresholds_seconds: WARNING_THRESHOLDS,
      count_marked_answered: exam.count_marked_answered,
      calculator: exam.calculator, scratchpad: exam.scratchpad,
      fullscreen_required: exam.fullscreen_required, tab_switch_limit: exam.tab_switch_limit,
      auto_submit_on_violations: exam.auto_submit_on_violations, watermark: exam.watermark
    }
  end

  def parts_payload
    by_part = exam_questions_by_part
    timing.parts.map do |entry|
      part = entry.part
      {
        id: part.id, name: part.name, position: part.position, subject_id: part.subject_id,
        question_count: by_part.fetch(part.id, []).size, question_ids: by_part.fetch(part.id, []),
        duration_minutes: part.duration_minutes, shares_timer: part.shares_timer,
        status: entry.status, remaining_seconds: entry.remaining_seconds
      }
    end
  end

  # exam_question ids per part, in this attempt's order
  def exam_questions_by_part
    @exam_questions_by_part ||= attempt.question_order.group_by { |id| part_of[id] }
  end

  def part_of
    @part_of ||= ExamQuestion.where(id: attempt.question_order).pluck(:id, :exam_part_id).to_h
  end

  def responses
    @responses ||= attempt.responses.index_by(&:exam_question_id)
  end

  def palette
    overall = PALETTE_STATUSES.index_with(0)
    per_part = Hash.new { |h, k| h[k] = PALETTE_STATUSES.index_with(0) }
    responses.each_value do |response|
      overall[response.status] += 1
      per_part[part_of[response.exam_question_id]][response.status] += 1
    end
    { overall: overall, parts: exam.parts.map { |p| { part_id: p.id, counts: per_part[p.id] } } }
  end

  def questions_payload
    wanted = options[:question_ids]&.map(&:to_i)
    ids = wanted ? attempt.question_order & wanted : attempt.question_order
    loaded = ExamQuestion.where(id: ids).includes(*question_includes).index_by(&:id)
    ids.filter_map do |id|
      eq = loaded[id]
      next unless eq

      number = attempt.question_order.index(id) + 1
      question = StudentQuestionSerializer.new(eq.question_version, exam_question: eq, number: number,
                                                                    option_order: attempt.option_orders[id.to_s],
                                                                    include_key: false, include_solution: false).as_json
      question.merge(response: self.class.response_json(responses.fetch(id)))
    end
  end

  def question_includes
    [:question, { question_version: [{ question_image_attachment: :blob }, { reference_images_attachments: :blob },
                                     { options: { image_attachment: :blob } }, :question] }]
  end

  def resume_info
    info = options[:resume]
    { resumed: info.resumed, paused_seconds: info.paused_seconds, credited_seconds: info.credited_seconds,
      time_cut_seconds: info.time_cut_seconds, time_cut: info.time_cut_seconds.positive? }
  end
end
