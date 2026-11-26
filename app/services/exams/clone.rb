module Exams
  # POST /exams/:id/clone - a new draft owned by the caller with the same settings, parts, questions and selection rules.
  # The schedule, assignments, results and publish state are not copied. Frozen versions are refreshed to each question's
  # current version.
  class Clone < BaseService
    SKIP = %w[id status creator_id is_demo window_start_at window_end_at hard_login_at hard_end_at published_at cancelled_at
              results_published_at result_publish_at objection_deadline_at created_at updated_at title].freeze

    COPIED_QUESTION_FIELDS = %w[position marks negative_marks locked source rule_key key_override marks_overridden].freeze

    def initialize(exam:, user:, title: nil, include_questions: true)
      super()
      @exam = exam
      @user = user
      @title = title.presence
      @include_questions = include_questions
    end

    def call
      Access.new(@user).authorize!(@exam)
      Exam.transaction do
        copy = Exam.create!(@exam.attributes.except(*SKIP).merge(title: @title || "Copy of #{@exam.title}".first(250), creator: @user,
                                                                 status: 'draft'))
        copy.grade_ids = @exam.grade_ids
        part_map = copy_parts(copy)
        copy_questions(copy, part_map) if @include_questions
        copy_rules(copy, part_map)
        Reposition.call(exam: copy)
        copy.reload
      end
    end

    private

    def copy_parts(copy)
      @exam.parts.to_h do |part|
        [part.id, copy.parts.create!(part.attributes.slice('name', 'subject_id', 'position', 'question_count', 'duration_minutes',
                                                           'shares_timer', 'marks_per_question', 'negative_marks'))]
      end
    end

    def copy_questions(copy, part_map)
      @exam.exam_questions.includes(:question).find_each do |eq|
        ExamQuestion.create!(eq.attributes.slice(*COPIED_QUESTION_FIELDS)
                               .merge(exam: copy, exam_part: part_map.fetch(eq.exam_part_id), question_id: eq.question_id,
                                      question_version_id: eq.question.current_version_id || eq.question_version_id))
      end
    end

    def copy_rules(copy, part_map)
      @exam.selection_rules.each do |rule|
        part = part_map[rule.exam_part_id]
        copy.selection_rules.create!(exam_part: part, position: rule.position, config: rule.config.merge('part_id' => part&.id))
      end
    end
  end
end
