# Full exam for the builder: details, pattern, settings, schedule, parts, assignments, stored selection rules and a
# validation summary.
# object: Exam; options: stats:
class ExamDetailSerializer < ExamSerializer
  SETTINGS = %i[navigation allow_back shuffle_questions shuffle_options early_submit early_submit_after_minutes part_wise_timing
                part_switching timer_mode heartbeat_timeout_seconds max_pauses max_paused_seconds count_marked_answered calculator
                scratchpad fullscreen_required tab_switch_limit auto_submit_on_violations watermark].freeze
  RESULTS = %i[result_publish_mode result_visibility show_solutions show_answers allow_objections].freeze

  def as_json(*)
    exam = object
    report = Exams::Validate.call(exam: exam)
    super.merge(
      description: exam.description, instructions: exam.instructions,
      **class_and_scope(exam),
      pattern: pattern(exam),
      settings: SETTINGS.index_with { |k| exam.public_send(k) },
      results: results(exam),
      schedule: { window_start_at: time(exam.window_start_at), window_end_at: time(exam.window_end_at),
                  hard_login_at: time(exam.hard_login_at), hard_end_at: time(exam.hard_end_at), duration_minutes: exam.duration_minutes },
      parts: parts(exam),
      assignments: ExamAssignmentsSerializer.new(exam).as_json,
      selection_rules: exam.selection_rules.map { |r| { id: r.id, part_id: r.exam_part_id, config: r.config } },
      validation: report.summary,
      warnings: report.warnings.pluck(:message),
      editable: editable(exam)
    )
  end

  private

  # The classes the exam is for, and how far down the syllabus a subject / section / chapter / topic test goes.
  def class_and_scope(exam)
    { grade_ids: exam.grade_ids.sort,
      scope: { subject_id: exam.scope_subject_id, section_id: exam.scope_section_id, chapter_id: exam.scope_chapter_id,
               topic_id: exam.scope_topic_id } }
  end

  def pattern(exam)
    { total_questions: exam.total_questions, total_marks: exam.total_marks.to_f, marks_per_question: exam.marks_per_question.to_f,
      negative_marking: exam.negative_marking, negative_marks: exam.negative_marks.to_f, multiple_scheme: exam.multiple_scheme,
      numerical_negative: exam.numerical_negative, selection_mode: exam.selection_mode }
  end

  def results(exam)
    RESULTS.index_with { |k| exam.public_send(k) }.merge(
      result_publish_at: time(exam.result_publish_at), results_published_at: time(exam.results_published_at),
      objection_deadline_at: time(exam.objection_deadline_at)
    )
  end

  def parts(exam)
    counts = ExamQuestion.where(exam_id: exam.id).group(:exam_part_id).count
    exam.parts.includes(:subject).map { |p| ExamPartSerializer.new(p, selected: counts.fetch(p.id, 0)).as_json }
  end

  # What the wizard may still change in the current state.
  def editable(exam)
    draft = exam.draft?
    before_start = exam.published? && Time.current < exam.window_start_at
    {
      details: draft || before_start, pattern: draft, questions: draft, parts: draft, schedule: draft || before_start,
      settings: draft || before_start, assignments: !exam.cancelled? && exam.phase != 'closed',
      hard_end_extension: exam.published? && !before_start, result_settings: !exam.cancelled?
    }
  end
end
