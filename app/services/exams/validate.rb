module Exams
  # GET /exams/:id/validation - the pre-publish checklist. Errors block publishing, warnings do not.
  #   report = Exams::Validate.call(exam: exam)
  #   report.checks   # [{ key:, ok:, message:, severity: 'error' | 'warning' }]
  #   report.can_publish?
  class Validate < BaseService
    Report = Struct.new(:checks) do
      def errors = checks.select { |c| !c[:ok] && c[:severity] == 'error' }
      def warnings = checks.select { |c| !c[:ok] && c[:severity] == 'warning' }
      def can_publish? = errors.empty?

      def summary
        { can_publish: can_publish?, error_count: errors.size, warning_count: warnings.size }
      end
    end

    TIMING_HELP = 'With part-wise timing every timer needs a duration and the timers must add up to the exam duration.'.freeze

    def initialize(exam:, now: Time.current)
      super()
      @exam = exam
      @now = now
    end

    def call
      @eqs = @exam.exam_questions.includes(:exam_part, question: :current_version, question_version: []).to_a
      @checks = []
      parts_present
      question_count
      part_counts
      duplicates
      question_state
      in_scope
      answer_keys
      marks_consistent
      part_timing
      schedule
      roster
      Report.new(@checks)
    end

    private

    def add(key, passed, message, severity = 'error')
      @checks << { key: key, ok: passed, message: message, severity: severity }
    end

    def parts_present
      parts = @exam.parts
      single = Attributes::SINGLE_SUBJECT_CATEGORIES.include?(@exam.category)
      ok = parts.any? && (!single || parts.size == 1)
      problem = single ? 'A single-subject exam needs exactly one part.' : 'Add at least one part (subject).'
      add('parts', ok, ok ? "#{parts.size} part(s)" : problem)
    end

    def question_count
      ok = @eqs.size == @exam.total_questions && @exam.total_questions.positive?
      add('question_count', ok, ok ? "#{@eqs.size} questions" : "The exam needs #{@exam.total_questions} questions but has #{@eqs.size}.")
    end

    def part_counts
      @exam.parts.each do |part|
        have = @eqs.count { |e| e.exam_part_id == part.id }
        ok = have == part.question_count
        add("part_count:#{part.id}", ok,
            ok ? "#{part.name}: #{have} questions" : "#{part.name} needs #{part.question_count} questions but has #{have}.")
      end
      sum = @exam.parts.sum(&:question_count)
      return unless @exam.parts.any? && sum != @exam.total_questions

      add('parts_total', sum == @exam.total_questions,
          "Parts add up to #{sum} questions but the exam total is #{@exam.total_questions}.")
    end

    def duplicates
      dup_ids = @eqs.group_by(&:question_id).select { |_id, list| list.size > 1 }.keys
      add('no_duplicates', dup_ids.empty?, dup_ids.empty? ? 'No duplicate questions' : "Questions used twice: #{dup_ids.join(', ')}.")
    end

    # A chapter test only holds questions of its chapter, and so on; older exams without a scope are not checked.
    def in_scope
      return unless @exam.scope_node || @exam.grade_ids.any?

      allowed = @exam.restrict_to_scope(Question.all).where(id: @eqs.map(&:question_id)).pluck(:id).to_set
      outside = @eqs.reject { |e| allowed.include?(e.question_id) }
      listed = outside.map { |e| "##{e.question_id}" }.join(', ')
      message = "Questions outside the exam's class or scope: #{listed}."
      message = "Every question is inside the exam's class and scope" if outside.empty?
      add('in_scope', outside.empty?, message)
    end

    def question_state # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      bad = @eqs.filter_map do |e|
        q = e.question
        reason = if q.nature_subjective? || q.answer_type_subjective? then 'subjective'
                 elsif q.status != 'ready' then "not ready (#{q.status})"
                 elsif q.current_version_id.nil? then 'has no version'
                 end
        "##{q.id} #{reason}" if reason
      end
      add('question_status', bad.empty?,
          bad.empty? ? 'Every question is ready and objective' : "Questions that cannot be used: #{bad.join(', ')}.")
    end

    def answer_keys
      bad = @eqs.reject { |e| key_ok?(e) }.map { |e| "##{e.question_id}" }
      add('answer_keys', bad.empty?,
          bad.empty? ? 'Every question has an answer key' : "Questions without a valid answer key: #{bad.join(', ')}.")
    end

    def key_ok?(exam_question)
      question = exam_question.question
      version = question.current_version || exam_question.question_version
      key = version.answer_key.merge((exam_question.key_override || {}).symbolize_keys)
      if question.answer_type_numerical?
        !key[:numeric_answer].nil? || (!key[:numeric_min].nil? && !key[:numeric_max].nil?)
      elsif question.answer_type_single?
        key[:correct_options].size == 1
      else
        key[:correct_options].any?
      end
    end

    def marks_consistent
      expected = Marking.expected_total(@exam)
      ok = Marking.consistent?(@exam)
      total = @exam.total_marks.to_f
      message = ok ? "Total marks #{total}" : "Total marks (#{total}) differ from questions x marks (#{expected.to_f})."
      add('marks_consistent', ok, message, 'warning')
      return if @eqs.empty?

      actual = @eqs.sum(&:marks)
      return unless (actual - @exam.total_marks).abs >= 0.005

      add('question_marks', (actual - @exam.total_marks).abs < 0.005,
          "The questions carry #{actual.to_f} marks in total but the exam total is #{@exam.total_marks.to_f}.", 'warning')
    end

    def part_timing
      return unless @exam.part_wise_timing

      # one duration per timing block: the block's first part carries it (parts sharing a timer carry none)
      heads = ExamPart.timing_blocks(@exam.parts).map(&:first)
      missing = heads.select { |p| p.duration_minutes.to_i <= 0 }
      ok = missing.empty? && heads.sum { |p| p.duration_minutes.to_i } == @exam.duration_minutes
      message = ok ? 'Part timings add up to the exam duration' : TIMING_HELP
      add('part_timing', ok, message)
    end

    def schedule # rubocop:disable Metrics/CyclomaticComplexity
      e = @exam
      missing = Schedule::FIELDS.select { |f| e.public_send(f).nil? }
      if missing.any?
        add('schedule', false, "Set #{missing.join(', ')}.")
        return
      end
      e.valid?
      problems = e.errors.messages.slice(*Schedule::FIELDS, :duration_minutes).flat_map { |attr, msgs| msgs.map { |m| "#{attr} #{m}" } }
      problems << 'The window must start in the future.' if e.draft? && e.window_start_at <= @now
      add('schedule', problems.empty?, problems.empty? ? 'Schedule is valid' : problems.join(' '))
    end

    def roster
      size = @exam.draft? ? ResolveRoster.call(exam: @exam).size : @exam.exam_students.count
      add('roster', size.positive?,
          size.positive? ? "#{size} students assigned" : 'Assign the exam to at least one student, batch or class.')
    end
  end
end
