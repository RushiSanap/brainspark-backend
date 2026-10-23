module Objections
  # Objections of an exam grouped by question. Teachers only see objections of students in their batches.
  class GroupedList < BaseService
    def initialize(exam:, status: nil, batch_ids: nil)
      super()
      @exam = exam
      @status = status.presence
      @batch_ids = batch_ids
      return unless @status && Objection.statuses.keys.exclude?(@status)

      raise UnprocessableError,
            "status must be one of #{Objection.statuses.keys.join(', ')}"
    end

    def call # rubocop:disable Metrics/CyclomaticComplexity
      rel = Objection.where(exam_question_id: @exam.exam_questions.select(:id)).includes(:resolved_by, student: { student_profile: :batch })
      rel = rel.where(status: @status) if @status
      rel = rel.where(student_id: StudentProfile.where(batch_id: @batch_ids).select(:user_id)) unless @batch_ids.nil?
      grouped = rel.order(:created_at, :id).group_by(&:exam_question_id)
      return [] if grouped.empty?

      questions = load_questions(grouped.keys)
      numbers = @exam.exam_questions.pluck(:id).each_with_index.to_h { |id, i| [id, i + 1] }
      ordered = questions.sort_by { |exam_question| numbers[exam_question.id] }
      ordered.map { |exam_question| group(exam_question, numbers[exam_question.id], grouped[exam_question.id]) }
    end

    private

    def load_questions(ids)
      versions = [:options, { question_image_attachment: :blob }, { reference_images_attachments: :blob },
                  { options: { image_attachment: :blob } }]
      ExamQuestion.where(id: ids).includes(:exam_part, { question: %i[chapter topic] }, { question_version: versions })
    end

    def group(exam_question, number, objections)
      pending = objections.count { |o| o.status == 'pending' }
      {
        exam_question_id: exam_question.id, number: number, part: exam_question.exam_part.name,
        chapter: exam_question.question.chapter.name, topic: exam_question.question.topic.name,
        answer_type: exam_question.question.answer_type, count: objections.size, pending_count: pending,
        status: status_of(objections, pending), dropped_mode: exam_question.dropped_mode,
        key_changed: exam_question.key_override.present?,
        question: StudentQuestionSerializer.new(exam_question.question_version, exam_question: exam_question, number: number,
                                                                                include_key: true).as_json,
        objections: objections.map { |o| ObjectionAdminSerializer.new(o).as_json }
      }
    end

    # pending while anything is open, otherwise the status of the latest decision.
    def status_of(objections, pending)
      return 'pending' if pending.positive?

      objections.max_by { |o| o.resolved_at || o.created_at }.status
    end
  end
end
