module Api
  module V1
    module Student
      class PracticeController < BaseController
        # GET /student/practice/wrong_questions?subject_id=&topic_id=&page=
        # Questions answered wrong (or only partly right) in exams whose results are published. Untimed, never ranked.
        def wrong_questions # rubocop:disable Metrics/AbcSize
          lookup = ::Student::PublishedQuestions.new(student: current_user)
          scope = Response.where(attempt_id: lookup.attempt_ids, outcome: %w[wrong partial]).joins(:attempt, exam_question: :question)
                          .includes(:attempt, exam_question: [:exam, :question, { question_version: lookup.version_includes }])
                          .order('attempts.submitted_at DESC, responses.id')
          scope = scope.where(questions: { subject_id: params[:subject_id] }) if params[:subject_id].present?
          scope = scope.where(questions: { topic_id: params[:topic_id] }) if params[:topic_id].present?
          pagy, records = pagy(scope, limit: [(params[:per_page].presence || 20).to_i, 100].min, page: params[:page].presence&.to_i || 1)
          render json: { data: records.map do |r|
            item(r)
          end, meta: { page: pagy.page, per_page: pagy.limit, total: pagy.count, pages: pagy.pages } }
        end

        private

        def item(response)
          eq = response.exam_question
          number = response.attempt.question_order.index(eq.id).to_i + 1
          StudentResultReviewSerializer.new(response, exam: eq.exam, number: number,
                                                      option_order: response.attempt.option_orders[eq.id.to_s]).as_json
                                       .merge(exam: { id: eq.exam.id, title: eq.exam.title }, subject_id: eq.question.subject_id,
                                              topic_id: eq.question.topic_id)
        end
      end
    end
  end
end
