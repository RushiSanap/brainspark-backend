module Objections
  # Applies a staff decision about one exam question and everything that follows from it:
  #
  #   reject          -> nothing changes in the scoring
  #   change_key      -> key_override = { correct_options: [...] } (option questions) or
  #                      { numeric_answer:, numeric_min:, numeric_max: } (numerical); a drop is cleared
  #   accept_multiple -> single-answer questions only: key_override.correct_options = the current key plus the extra labels.
  #                      Evaluation::Scorer accepts a single-answer response when the chosen option is ANY of correct_options.
  #   drop            -> dropped_mode = full_marks (everyone gets the marks) | excluded (question leaves the scoring)
  #   reset           -> (direct key fix only) key_override = nil, dropped_mode = none
  #
  # All pending objections of the question get the matching status. Unless the resolution is `reject`,
  # Evaluation::ReevaluateExam runs exactly once (after the changes are committed) and students are notified in-app.
  class ApplyResolution < BaseService
    STATUSES = { 'reject' => 'rejected', 'change_key' => 'key_changed', 'accept_multiple' => 'multiple_accepted',
                 'drop' => 'dropped', 'reset' => 'key_changed' }.freeze
    OBJECTION_RESOLUTIONS = %w[reject change_key accept_multiple drop].freeze
    DROP_MODES = %w[full_marks excluded].freeze
    Outcome = Struct.new(:exam_question, :resolved_objections, :changeset, :reevaluated, keyword_init: true)

    # params: ActionController::Parameters or Hash with correct_options, numeric_answer, numeric_min, numeric_max, dropped_mode
    def initialize(exam_question:, resolution:, actor:, note: nil, params: {}, allowed: OBJECTION_RESOLUTIONS) # rubocop:disable Metrics/ParameterLists
      super()
      @eq = exam_question
      @resolution = resolution.to_s
      @actor = actor
      @note = note.to_s.strip.presence
      @params = params
      raise UnprocessableError, "resolution must be one of #{allowed.join(', ')}" unless allowed.include?(@resolution)
    end

    def call
      changes = build_changes
      before = { key_override: @eq.key_override, dropped_mode: @eq.dropped_mode }
      resolved = nil
      ExamQuestion.transaction do
        @eq.update!(changes) if changes.any?
        resolved = resolve_pending
      end
      reevaluate = @resolution != 'reject'
      Evaluation::ReevaluateExam.call(exam: @eq.exam) if reevaluate
      notify(resolved)
      Outcome.new(exam_question: @eq, resolved_objections: resolved, reevaluated: reevaluate,
                  changeset: { exam_question_id: @eq.id, resolution: @resolution, before: before,
                               after: { key_override: @eq.key_override, dropped_mode: @eq.dropped_mode } })
    end

    private

    def question = @eq.question
    def version = @eq.question_version
    def option_question? = question.answer_type_single? || question.answer_type_multiple?

    def build_changes
      case @resolution
      when 'change_key' then { key_override: new_key, dropped_mode: 'none' }
      when 'accept_multiple' then { key_override: with_accepted_options, dropped_mode: 'none' }
      when 'drop' then { dropped_mode: drop_mode }
      when 'reset' then { key_override: nil, dropped_mode: 'none' }
      else {}
      end
    end

    def new_key
      option_question? ? option_key : numeric_key
    end

    def option_key
      labels = labels_param
      raise UnprocessableError, 'correct_options is required' if labels.empty?
      if question.answer_type_single? && labels.size != 1
        raise UnprocessableError,
              'A single-answer question needs exactly one correct option'
      end

      { correct_options: labels }
    end

    def numeric_key
      answer = decimal(:numeric_answer)
      min = decimal(:numeric_min)
      max = decimal(:numeric_max)
      raise UnprocessableError, 'numeric_min and numeric_max must be given together' if min.nil? != max.nil?
      raise UnprocessableError, 'Give numeric_answer or numeric_min and numeric_max' if answer.nil? && min.nil?
      raise UnprocessableError, 'numeric_min must not be above numeric_max' if min && min > max

      { numeric_answer: answer, numeric_min: min, numeric_max: max }
    end

    def with_accepted_options
      unless question.answer_type_single?
        raise UnprocessableError, 'accept_multiple applies to single-answer questions. Use change_key for other types.'
      end

      key = @eq.effective_key[:correct_options].to_a
      extra = labels_param - key
      raise UnprocessableError, 'correct_options must list at least one option that is not already correct' if extra.empty?

      (@eq.key_override || {}).stringify_keys.merge('correct_options' => (key + extra).uniq.sort)
    end

    def drop_mode
      mode = @params[:dropped_mode].presence || 'full_marks'
      raise UnprocessableError, "dropped_mode must be one of #{DROP_MODES.join(', ')}" unless DROP_MODES.include?(mode)

      mode
    end

    def labels_param
      valid = version.option_labels
      labels = Array(@params[:correct_options]).map { |l| l.to_s.strip.upcase }.compact_blank.uniq.sort
      bad = labels - valid
      raise UnprocessableError, "Unknown option(s): #{bad.join(', ')}. This question has #{valid.join(', ')}." if bad.any?

      labels
    end

    def decimal(field)
      value = @params[field]
      return nil if value.blank?

      BigDecimal(value.to_s).to_f
    rescue ArgumentError
      raise UnprocessableError, "#{field} must be a number"
    end

    def resolve_pending
      pending = @eq.objections.where(status: 'pending').to_a
      return [] if pending.empty?

      now = Time.current
      ids = pending.map(&:id)
      Objection.where(id: ids).update_all(status: STATUSES.fetch(@resolution), resolution_note: @note, # rubocop:disable Rails/SkipsModelValidations
                                          resolved_by_id: @actor.id, resolved_at: now, updated_at: now)
      Objection.where(id: ids).to_a
    end

    def number
      @number ||= @eq.exam.exam_questions.pluck(:id).index(@eq.id).to_i + 1
    end

    def notify(resolved)
      exam = @eq.exam
      if @resolution == 'reject'
        return if resolved.empty?

        Notifications::Broadcast.call(users: User.where(id: resolved.map(&:student_id)), kind: 'objection_resolved', email: false,
                                      title: "Objection reviewed: #{exam.title}",
                                      body: "Your objection to question #{number} was reviewed and the key stays as it is.#{note_suffix}",
                                      data: { exam_id: exam.id, exam_question_id: @eq.id, resolution: 'rejected' })
      else
        students = User.where(id: Attempt.where(exam_id: exam.id, status: %w[submitted auto_submitted]).select(:student_id))
        Notifications::Broadcast.call(users: students, kind: 'answer_key_changed', email: false,
                                      title: "Answer key updated: #{exam.title}",
                                      body: "Question #{number} was reviewed (#{@resolution.tr('_', ' ')}). " \
                                            "Your score and rank were recalculated.#{note_suffix}",
                                      data: { exam_id: exam.id, exam_question_id: @eq.id, resolution: @resolution })
      end
    end

    def note_suffix
      @note ? " Note: #{@note}" : ''
    end
  end
end
