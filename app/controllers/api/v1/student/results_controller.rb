module Api
  module V1
    module Student
      class ResultsController < BaseController
        FILTERS = %w[all correct wrong partial skipped marked].freeze

        # GET /student/results
        def index
          attempts = latest_finished_attempts
          results = Result.where(attempt_id: attempts.map(&:id)).index_by(&:attempt_id)
          rows = attempts.sort_by { |a| a.submitted_at || a.started_at }.reverse
                         .map { |a| StudentResultRowSerializer.new(a, result: results[a.id]).as_json }
          render json: { data: rows }
        end

        # GET /student/results/:exam_id
        def show
          context = load_context
          render json: { data: StudentResultSerializer.new(context.result, context: context).as_json }
        end

        # GET /student/results/:exam_id/review?filter=all|correct|wrong|partial|skipped|marked&page=&per_page=
        def review # rubocop:disable Metrics/AbcSize
          context = load_context
          filter = params[:filter].presence || 'all'
          raise UnprocessableError, "filter must be one of #{FILTERS.join(', ')}" unless FILTERS.include?(filter)

          scope = filtered_responses(context.attempt, filter)
          pagy, records = pagy(scope, limit: per_page, page: params[:page].presence&.to_i || 1)
          objections = Objection.where(student_id: current_user.id,
                                       exam_question_id: records.map(&:exam_question_id)).index_by(&:exam_question_id)
          items = records.map do |response|
            number = context.attempt.question_order.index(response.exam_question_id).to_i + 1
            StudentResultReviewSerializer.new(response, context: context, number: number, objection: objections[response.exam_question_id],
                                                        option_order: context.attempt.option_orders[response.exam_question_id.to_s]).as_json
          end
          render json: { data: items,
                         meta: { page: pagy.page, per_page: pagy.limit, total: pagy.count, pages: pagy.pages, filter: filter } }
        end

        # GET /student/results/:exam_id/rank_list   (exams with result_visibility full_list only)
        def rank_list
          context = load_context
          unless context.visibility.rank_list?
            raise ExamRuleError.new('The rank list is not available for this exam.',
                                    code: 'rank_list_hidden')
          end

          stats = Results::Stats.new(context.exam)
          scope = stats.counted.where(student_id: assigned_student_ids(context.exam)).where.not(rank_overall: nil)
                       .includes(:batch, student: :student_profile).order(:rank_overall, :id)
          render_page(scope, StudentResultRankRowSerializer, me_id: current_user.id)
        end

        # GET /student/results/:exam_id/scorecard.pdf
        def scorecard
          send_pdf(Pdf::Scorecard.call(**pdf_args), 'scorecard')
        end

        # GET /student/results/:exam_id/summary.pdf
        def summary
          send_pdf(Pdf::Summary.call(**pdf_args), 'summary')
        end

        # GET /student/results/:exam_id/response_sheet.pdf
        def response_sheet
          context = load_context
          unless context.visibility.answers? || context.visibility.solutions?
            raise ExamRuleError.new('Answers and solutions are not shown for this exam.', code: 'answers_hidden')
          end

          send_pdf(Pdf::ResponseSheet.call(**pdf_args(context)), 'response-sheet')
        end

        private

        def load_context
          ::Student::ResultContext.load(student: current_user, exam_id: params[:exam_id] || params[:id])
        end

        def per_page
          [(params[:per_page].presence || 20).to_i, 100].min
        end

        def pdf_args(context = load_context)
          { student: current_user, exam: context.exam, attempt: context.attempt, result: context.result }
        end

        def send_pdf(data, name)
          send_data data, type: 'application/pdf', disposition: 'attachment', filename: "#{name}-exam-#{params[:exam_id]}.pdf"
        end

        def latest_finished_attempts
          Attempt.where(student_id: current_user.id, status: %w[submitted auto_submitted]).joins(:exam)
                 .where(exams: { is_demo: false }).includes(:exam).order(:attempt_number).to_a
                 .group_by(&:exam_id).values.map(&:last)
        end

        def assigned_student_ids(exam)
          ExamStudent.where(exam_id: exam.id).select(:student_id)
        end

        def filtered_responses(attempt, filter)
          scope = attempt.responses.includes(exam_question: [:question, { question_version: review_includes }])
          scope = case filter
                  when 'correct' then scope.where(outcome: 'correct')
                  when 'wrong' then scope.where(outcome: 'wrong')
                  when 'partial' then scope.where(outcome: 'partial')
                  when 'skipped' then scope.where(outcome: 'unattempted')
                  when 'marked' then scope.where(status: %w[marked answered_marked])
                  else scope
                  end
          ordering(scope, attempt)
        end

        def review_includes
          [:question, { question_image_attachment: :blob }, { reference_images_attachments: :blob }, { solution_image_attachment: :blob },
           { options: { image_attachment: :blob } }]
        end

        # Rows come back in the order the student saw the questions.
        def ordering(scope, attempt)
          ids = attempt.question_order
          return scope.order(:id) if ids.empty?

          scope.order(Arel.sql("array_position(ARRAY[#{ids.map(&:to_i).join(',')}]::bigint[], responses.exam_question_id)"))
        end
      end
    end
  end
end
