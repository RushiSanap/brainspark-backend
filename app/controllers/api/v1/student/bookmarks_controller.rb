module Api
  module V1
    module Student
      class BookmarksController < BaseController
        # GET /student/bookmarks
        def index # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
          bookmarks = Bookmark.where(student_id: current_user.id).includes(:exam).order(created_at: :desc)
          pagy, records = pagy(bookmarks, limit: params[:per_page].presence&.to_i || 50, page: params[:page].presence&.to_i || 1)
          lookup = ::Student::PublishedQuestions.new(student: current_user).exam_questions_by_question(records.map(&:question_id))
          rows = records.map do |bookmark|
            candidates = lookup[bookmark.question_id].to_a
            eq = candidates.find { |c| c.exam_id == bookmark.exam_id } || candidates.first
            StudentResultBookmarkSerializer.new(bookmark, exam_question: eq).as_json
          end
          render json: { data: rows, meta: { page: pagy.page, per_page: pagy.limit, total: pagy.count, pages: pagy.pages } }
        end

        # POST /student/bookmarks  { question_id, exam_id?, note? }   (idempotent; only questions from exams with published results)
        def create
          eq = ::Student::PublishedQuestions.new(student: current_user).exam_question_for(params.require(:question_id),
                                                                                          exam_id: params[:exam_id].presence)
          unless eq
            raise ExamRuleError.new('You can bookmark only questions from exams whose results are published.',
                                    code: 'question_not_available')
          end

          bookmark = Bookmark.find_or_initialize_by(student_id: current_user.id, question_id: eq.question_id)
          created = bookmark.new_record?
          bookmark.exam_id = eq.exam_id if created
          bookmark.note = params[:note] if params.key?(:note)
          bookmark.save!
          render json: { data: StudentResultBookmarkSerializer.new(bookmark, exam_question: eq).as_json }, status: created ? :created : :ok
        end

        # DELETE /student/bookmarks/:id
        def destroy
          Bookmark.where(student_id: current_user.id).find(params.expect(:id)).destroy!
          head :no_content
        end
      end
    end
  end
end
