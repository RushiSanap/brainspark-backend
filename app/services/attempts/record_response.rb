module Attempts
  # Applies answer-sync actions to an attempt: visit | save | clear | mark | save_and_mark.
  #
  #   Attempts::RecordResponse.call(attempt:, items: [{ exam_question_id:, action:, selected_options:, numeric_value:,
  #                                                    time_spent_seconds:, client_seq: }], ip:, user_agent:, batch: false)
  #
  # Idempotent and ordered: an item whose client_seq is <= the stored seq of that response is ignored (applied: false)
  # and the current response is returned. Items are applied in client_seq order. With batch: false the first rule or
  # validation error is raised; with batch: true each item gets its own result/error entry and the rest still apply.
  class RecordResponse < BaseService
    ACTIONS = %w[visit save clear mark save_and_mark].freeze
    MARKED = %w[marked answered_marked].freeze
    MAX_TIME_DELTA = 3600
    MAX_NUMERIC = BigDecimal('1e13')
    MAX_SEQ = 2**53

    Item = Struct.new(:exam_question_id, :action, :selected_options, :numeric_value, :time_spent_seconds, :client_seq, keyword_init: true)
    Entry = Struct.new(:exam_question_id, :client_seq, :applied, :response, :error, keyword_init: true)

    def initialize(attempt:, items:, ip: nil, user_agent: nil, batch: false, now: Time.current) # rubocop:disable Lint/MissingSuper, Metrics/ParameterLists
      @attempt = attempt
      @items = Array(items).map { |i| build_item(i) }
      @ip = ip
      @user_agent = user_agent
      @batch = batch
      @now = now
    end

    # -> Array<Entry>
    def call
      Refresh.call(attempt: @attempt, now: @now, ip: @ip, user_agent: @user_agent)
      assert_writable!
      entries = []
      @attempt.with_lock do
        assert_writable!
        prepare
        entries = @items.sort_by { |i| i.client_seq.to_i }.map { |item| process(item) }
        persist_attempt_changes
      end
      entries
    end

    private

    def build_item(raw)
      h = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
      h = h.with_indifferent_access
      Item.new(exam_question_id: h[:exam_question_id].to_s.to_i, action: h[:action].to_s, selected_options: h[:selected_options],
               numeric_value: h[:numeric_value], time_spent_seconds: h[:time_spent_seconds], client_seq: parse_seq(h[:client_seq]))
    end

    def parse_seq(value)
      Integer(value.to_s, 10)
    rescue ArgumentError
      nil
    end

    def assert_writable!
      raise ExamRuleError.new('This attempt has already been submitted.', code: 'attempt_finished') if @attempt.finished?
      raise ExamRuleError.new('The timer is paused. Press Resume to continue.', code: 'attempt_paused') if @attempt.paused?
    end

    def prepare
      @exam = @attempt.exam
      @clock = Clock.new(@attempt, now: @now)
      @timing = PartTiming.new(@attempt, @clock)
      @order = @attempt.question_order
      @part_state = (@attempt.part_state || {}).dup
      @current_id = @attempt.current_exam_question_id
      ids = @items.map(&:exam_question_id).uniq
      @questions = ExamQuestion.where(id: ids, exam_id: @exam.id).includes(:question, :question_version).index_by(&:id)
      @responses = @attempt.responses.where(exam_question_id: ids).index_by(&:exam_question_id)
      @time_cap = @attempt.base_duration_seconds + @attempt.extra_seconds + @attempt.total_paused_seconds
    end

    def process(item)
      apply_item(item)
    rescue ExamRuleError, UnprocessableError => e
      raise unless @batch

      Entry.new(exam_question_id: item.exam_question_id, client_seq: item.client_seq, applied: false,
                error: { code: e.is_a?(ExamRuleError) ? e.code : 'invalid_answer', message: e.message })
    end

    def apply_item(item)
      validate_item!(item)
      response = @responses[item.exam_question_id]
      exam_question = @questions[item.exam_question_id]
      raise ActiveRecord::RecordNotFound, "Question #{item.exam_question_id} is not part of this attempt" unless response && exam_question

      if item.client_seq <= response.client_seq
        return Entry.new(exam_question_id: item.exam_question_id, client_seq: item.client_seq, applied: false,
                         response: response)
      end

      check_part!(exam_question)
      check_navigation!(exam_question)
      attrs = build_attributes(item, response, exam_question)
      save!(response, attrs, item, exam_question)
      Entry.new(exam_question_id: item.exam_question_id, client_seq: item.client_seq, applied: true, response: response)
    end

    def validate_item!(item)
      raise UnprocessableError, "action must be one of #{ACTIONS.join(', ')}" unless ACTIONS.include?(item.action)
      raise UnprocessableError, 'client_seq must be a positive integer' unless item.client_seq&.positive? && item.client_seq <= MAX_SEQ
      raise UnprocessableError, 'exam_question_id is required' unless item.exam_question_id.positive?
    end

    # --- rules ---

    def check_part!(exam_question)
      if @exam.part_wise_timing
        case @timing.status_for(exam_question.exam_part_id)
        when 'locked' then raise ExamRuleError.new('This part has not unlocked yet.', code: 'part_locked')
        when 'over' then raise ExamRuleError.new('Time for this part is over.', code: 'part_time_over')
        end
      elsif @exam.part_switching_fixed?
        check_fixed_part!(exam_question)
      end
    end

    def check_fixed_part!(exam_question)
      part_ids = @exam.parts.map(&:id)
      current = @part_state['current_part_id'] || part_ids.first
      return if part_ids.index(exam_question.exam_part_id) >= part_ids.index(current)

      raise ExamRuleError.new('You cannot go back to a previous part in this exam.', code: 'part_closed')
    end

    def check_navigation!(exam_question)
      return unless @exam.navigation_sequential?

      pos = @order.index(exam_question.id)
      raise ExamRuleError.new('Question is not part of this attempt.', code: 'navigation_not_allowed') unless pos

      current_pos = @order.index(@current_id) || 0
      if pos > furthest_position + 1
        raise ExamRuleError.new('Questions must be answered in order in this exam.', code: 'navigation_not_allowed')
      elsif !@exam.allow_back && pos < current_pos
        raise ExamRuleError.new('You cannot go back to a previous question in this exam.', code: 'navigation_not_allowed')
      end
    end

    def furthest_position
      @furthest_position ||= begin
        visited = @attempt.responses.where.not(status: 'not_visited').pluck(:exam_question_id)
        visited.filter_map { |id| @order.index(id) }.max || 0
      end
    end

    # --- value handling ---

    def build_attributes(item, response, exam_question) # rubocop:disable Metrics/CyclomaticComplexity
      attrs = { client_seq: item.client_seq, visited_at: response.visited_at || @now }
      case item.action
      when 'visit' then attrs[:status] = response.not_visited? ? 'not_answered' : response.status
      when 'save', 'save_and_mark' then attrs.merge!(save_attributes(item, exam_question))
      when 'clear' then attrs.merge!(selected_options: [], numeric_value: nil, answered_at: nil,
                                     status: MARKED.include?(response.status) ? 'marked' : 'not_answered')
      when 'mark' then attrs[:status] = response.answered_value? ? 'answered_marked' : 'marked'
      end
      attrs[:time_spent_seconds] = response.time_spent_seconds + time_delta(item)
      attrs
    end

    def save_attributes(item, exam_question)
      selected, numeric = normalise_answer(item, exam_question)
      has_value = selected.present? || !numeric.nil?
      marked = item.action == 'save_and_mark'
      status = if has_value then marked ? 'answered_marked' : 'answered'
               else marked ? 'marked' : 'not_answered'
               end
      { selected_options: selected, numeric_value: numeric, status: status, answered_at: has_value ? @now : nil }
    end

    def time_delta(item)
      raw = item.time_spent_seconds
      return 0 if raw.nil? || raw.to_s.strip.empty?

      delta = Integer(raw.to_s, 10)
      raise UnprocessableError, 'time_spent_seconds must not be negative' if delta.negative?

      [delta, MAX_TIME_DELTA].min
    rescue ArgumentError
      raise UnprocessableError, 'time_spent_seconds must be a whole number of seconds'
    end

    # Returns [selected_options (sorted labels), numeric_value] and enforces the answer shape of the question type.
    def normalise_answer(item, exam_question)
      question = exam_question.question
      labels = exam_question.question_version.option_labels
      if question.answer_type_numerical?
        unless blank_options?(item.selected_options)
          raise UnprocessableError,
                'A numerical question takes numeric_value, not selected_options.'
        end

        return [[], parse_numeric(item.numeric_value)]
      end

      raise UnprocessableError, 'This question takes selected_options, not numeric_value.' unless item.numeric_value.to_s.strip.empty?

      [parse_options(item.selected_options, question, labels), nil]
    end

    def blank_options?(value) = Array(value).reject { |v| v.to_s.strip.empty? }.empty?

    def parse_options(value, question, labels) # rubocop:disable Metrics/CyclomaticComplexity
      raise UnprocessableError, 'selected_options must be a list of option labels' unless value.nil? || value.is_a?(Array)

      chosen = Array(value).map { |v| v.to_s.strip.upcase }.reject(&:empty?).uniq.sort
      invalid = chosen - labels
      raise UnprocessableError, "Unknown option(s): #{invalid.join(', ')}" if invalid.any?
      if question.answer_type_single? && chosen.size > 1
        raise UnprocessableError,
              'Choose exactly one option for a single-correct question.'
      end

      chosen
    end

    def parse_numeric(value)
      return nil if value.nil? || value.to_s.strip.empty?

      number = BigDecimal(value.to_s.strip)
      raise UnprocessableError, 'numeric_value is out of range' unless number.finite? && number.abs < MAX_NUMERIC

      number.round(6)
    rescue ArgumentError, TypeError
      raise UnprocessableError, 'numeric_value must be a number'
    end

    # --- persistence ---

    def save!(response, attrs, item, exam_question)
      attrs[:time_spent_seconds] = [attrs[:time_spent_seconds], @time_cap].min
      response.update!(attrs)
      @current_id = exam_question.id
      @furthest = [furthest_position, @order.index(exam_question.id) || 0].max if @exam.navigation_sequential?
      advance_part(exam_question)
      return if item.action == 'visit'

      data = { exam_question_id: exam_question.id, action: item.action, status: response.status, client_seq: item.client_seq }
      @attempt.events.create!(kind: 'answer', ip_address: @ip, user_agent: @user_agent, data: data)
    end

    def advance_part(exam_question)
      return unless @exam.part_switching_fixed? && !@exam.part_wise_timing

      part_ids = @exam.parts.map(&:id)
      current = @part_state['current_part_id'] || part_ids.first
      return unless part_ids.index(exam_question.exam_part_id) > part_ids.index(current)

      @part_state['current_part_id'] = exam_question.exam_part_id
    end

    def persist_attempt_changes
      @attempt.update!(current_exam_question_id: @current_id, last_heartbeat_at: @now, part_state: @part_state)
    end
  end
end
