module Exams
  # POST /exams/:id/questions { part_id, question_ids[] } - manual selection.
  # Only ready objective questions; duplicates (within the request or already in the exam) are rejected.
  class AddQuestions < BaseService
    def initialize(exam:, user:, part_id:, question_ids:)
      super()
      @exam = exam
      @access = Access.new(user)
      @part_id = part_id
      @ids = Array(question_ids).map(&:to_i)
    end

    def call
      @access.authorize!(@exam)
      Guard.draft!(@exam)
      raise UnprocessableError, 'Choose at least one question.' if @ids.empty?
      raise UnprocessableError, 'The same question was sent twice.' if @ids.uniq.size != @ids.size

      Exam.transaction do
        @exam.lock!
        part = @exam.parts.find(@part_id)
        questions = load_questions(part)
        created = questions.each_with_index.map { |q, i| create_for(part, q, i) }
        Reposition.call(exam: @exam.reload)
        created
      end
    end

    private

    def load_questions(part)
      found = Question.where(id: @ids).index_by(&:id)
      errors = @ids.filter_map do |id|
        q = found[id]
        next "Question #{id} does not exist." unless q

        problem(q, part)
      end
      raise UnprocessableError, errors if errors.any?

      @access.assert_subjects!(found.values.map(&:subject_id))
      @ids.map { |id| found[id] }
    end

    def problem(question, part) # rubocop:disable Metrics/CyclomaticComplexity
      if question.nature_subjective? || question.answer_type_subjective?
        return "Question #{question.id} is subjective and cannot be used in an online exam."
      end
      return "Question #{question.id} is not ready (status: #{question.status})." unless question.status == 'ready'
      return "Question #{question.id} has no current version." unless question.current_version_id
      return "Question #{question.id} is already in this exam." if existing_ids.include?(question.id)
      if part.subject_id && part.subject_id != question.subject_id
        return "Question #{question.id} belongs to a different subject than part #{part.name}."
      end

      scope_problem(question)
    end

    def scope_problem(question)
      "Question #{question.id} is outside this exam's class or scope." unless @exam.permits_question?(question)
    end

    def existing_ids
      @existing_ids ||= @exam.exam_questions.pluck(:question_id).to_set
    end

    def create_for(part, question, index)
      ExamQuestion.create!({ exam: @exam, exam_part: part, question: question, question_version_id: question.current_version_id,
                             position: 1_000_000 + index, source: 'manual' }.merge(Marking.question_defaults(@exam, part, question)))
    end
  end
end
