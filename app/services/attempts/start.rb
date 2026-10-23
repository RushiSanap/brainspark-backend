module Attempts
  # Starts (or resumes) an attempt. Server time only. See Attempts::Eligibility for the rules.
  #   Attempts::Start.call(student:, exam:, accepted_instructions: true, ip:, user_agent:, auth_session:)
  #   -> Start::Outcome(attempt:, resumed:)
  class Start < BaseService
    Outcome = Struct.new(:attempt, :resumed, keyword_init: true)

    def initialize(student:, exam:, accepted_instructions:, ip: nil, user_agent: nil, auth_session: nil, now: Time.current) # rubocop:disable Lint/MissingSuper, Metrics/ParameterLists
      @student = student
      @exam = exam
      @accepted = accepted_instructions
      @ip = ip
      @user_agent = user_agent
      @auth_session = auth_session
      @now = now
    end

    def call
      raise UnprocessableError, 'You must accept the instructions before starting.' unless ActiveModel::Type::Boolean.new.cast(@accepted)

      existing = resumable_attempt
      return Outcome.new(attempt: existing, resumed: true) if existing

      block = eligibility.block
      raise ExamRuleError.new(block.message, code: block.code) if block

      create_attempt
    rescue ActiveRecord::RecordNotUnique
      Outcome.new(attempt: Attempt.open_attempts.find_by!(exam_id: @exam.id, student_id: @student.id), resumed: true)
    end

    private

    def exam_student
      return @exam_student if defined?(@exam_student)

      @exam_student = ExamStudent.find_by(exam_id: @exam.id, student_id: @student.id)
    end

    def latest_attempt
      unless defined?(@latest_attempt)
        @latest_attempt = Attempt.where(exam_id: @exam.id,
                                        student_id: @student.id).order(attempt_number: :desc).first
      end
      @latest_attempt
    end

    def eligibility
      @eligibility ||= Eligibility.new(exam: @exam, exam_student: exam_student, latest_attempt: latest_attempt, now: @now)
    end

    # An attempt that is still open (even if its student lost connection) is simply handed back.
    def resumable_attempt
      attempt = latest_attempt
      return nil unless attempt&.open?

      Refresh.call(attempt: attempt, now: @now, ip: @ip, user_agent: @user_agent)
      attempt.open? ? attempt : nil
    end

    def create_attempt
      raise ExamRuleError.new('This exam has no questions.', code: 'exam_has_no_questions') unless @exam.exam_questions.exists?

      number = eligibility.next_attempt_number
      order, option_orders = QuestionOrder.call(exam: @exam, student: @student, attempt_number: number)
      base, extra = eligibility.full_seconds
      attempt = nil
      Attempt.transaction do
        attempt = build_attempt(number, order, option_orders, base, extra)
        seed_responses(attempt, order)
        clear_retest
      end
      Outcome.new(attempt: attempt, resumed: false)
    end

    def build_attempt(number, order, option_orders, base, extra)
      attempt = Attempt.create!(
        exam: @exam, student: @student, attempt_number: number, status: 'in_progress', started_at: @now,
        effective_end_at: eligibility.effective_end_if_started(@now), base_duration_seconds: base, extra_seconds: extra,
        last_heartbeat_at: @now, question_order: order, option_orders: option_orders,
        current_exam_question_id: order.first, ip_address: @ip, user_agent: @user_agent, auth_session_id: @auth_session&.id
      )
      attempt.events.create!(kind: 'start', ip_address: @ip, user_agent: @user_agent,
                             data: { attempt_number: number, extra_seconds: extra, effective_end_at: attempt.effective_end_at.iso8601 })
      attempt
    end

    # One response per question; the first question is on screen, so it is already "visited".
    def seed_responses(attempt, order)
      rows = order.each_with_index.map do |eq_id, idx|
        { attempt_id: attempt.id, exam_question_id: eq_id, status: idx.zero? ? 'not_answered' : 'not_visited',
          visited_at: idx.zero? ? @now : nil, created_at: @now, updated_at: @now }
      end
      Response.insert_all!(rows) # rubocop:disable Rails/SkipsModelValidations
    end

    def clear_retest
      return unless eligibility.retest_pending?

      exam_student.update!(retest_attempt_number: nil)
    end
  end
end
