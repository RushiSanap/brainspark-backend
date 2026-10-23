module Student
  # The student dashboard: roster exams (plus demo exams) grouped into live / upcoming / completed.
  #   live      - the window is open and the student can start or resume (demo exams are always live)
  #   upcoming  - the window has not opened yet
  #   completed - attempt finished (or timed out), login closed, or cancelled
  # Never loads exam content.
  class ExamsOverview < BaseService
    Entry = Struct.new(:exam, :exam_student, :attempt, :result, :group)

    def initialize(student:, now: Time.current) # rubocop:disable Lint/MissingSuper
      @student = student
      @now = now
    end

    def call # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      entries = build_entries
      {
        live: sort(entries.select { |e| e.group == :live }) { |e| e.exam_student&.window_start_at || @now },
        upcoming: sort(entries.select { |e| e.group == :upcoming }) { |e| e.exam_student.window_start_at },
        completed: sort(entries.select do |e|
          e.group == :completed
        end, reverse: true) { |e| e.exam_student&.window_start_at || e.exam.created_at }
      }
    end

    private

    def build_entries # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      roster = ExamStudent.where(student_id: @student.id).includes(exam: { parts: :subject }, student: :student_profile)
                          .select { |es| %w[published cancelled].include?(es.exam.status) && !es.exam.is_demo }
      demos = Exam.where(is_demo: true, status: 'published').includes(parts: :subject).to_a
      exams = roster.map(&:exam) + demos
      attempts = latest_attempts(exams.map(&:id))
      results = Result.where(attempt_id: attempts.values.select(&:finished?).map(&:id)).index_by(&:attempt_id)

      roster.map { |es| entry(es.exam, es, attempts, results) } + demos.map { |exam| entry(exam, nil, attempts, results) }
    end

    def entry(exam, roster, attempts, results)
      attempt = attempts[exam.id]
      entry = Entry.new(exam, roster, attempt, attempt && results[attempt.id])
      entry.group = group_for(entry)
      entry
    end

    def latest_attempts(exam_ids)
      Attempt.where(student_id: @student.id, exam_id: exam_ids).order(:attempt_number).includes(:exam).index_by(&:exam_id)
    end

    def group_for(entry) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      exam = entry.exam
      return :live if exam.is_demo
      return :completed if exam.cancelled?

      eligibility = Attempts::Eligibility.new(exam: exam, exam_student: entry.exam_student, latest_attempt: entry.attempt, now: @now)
      return :live if eligibility.can_resume?

      start = eligibility.window_start_at
      return :upcoming if start && @now < start && (entry.attempt.nil? || eligibility.retest_pending?)
      return :live if eligibility.can_start?

      :completed
    end

    def sort(entries, reverse: false, &key)
      sorted = entries.sort_by(&key)
      reverse ? sorted.reverse : sorted
    end
  end
end
