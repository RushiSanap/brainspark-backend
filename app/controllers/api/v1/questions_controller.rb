module Api
  module V1
    class QuestionsController < ApplicationController
      before_action :require_staff!
      before_action :load_question,
                    only: %i[show update destroy versions preview duplicates duplicate ocr mark_ready flag_review archive unarchive]

      LIST_INCLUDES = [:subject, :section, :chapter, :topic, :target_exams, :question_grades, :created_by,
                       { current_version: { question_image_attachment: :blob } }].freeze
      DETAIL_INCLUDES = [{ versions: :created_by }, { current_version: [:created_by, { options: { image_attachment: :blob } }] }].freeze

      # GET /questions
      def index
        search = Questions::Search.new(params, user: current_user)
        render_page(search.sorted.includes(*LIST_INCLUDES), QuestionSerializer, editable_subject_ids: editable_subject_ids)
      end

      # GET /questions/facets
      def facets
        render json: { data: Questions::Facets.call(Questions::Search.new(params, user: current_user)) }
      end

      # GET /questions/tagging_queue?upload_batch=&mine=true&current_id=
      def tagging_queue
        queue = Questions::TaggingQueue.new(user: current_user, upload_batch: params[:upload_batch], mine: truthy?(params[:mine]),
                                            current_id: params[:current_id])
        pagy, records = pagy(queue.scope.includes(*LIST_INCLUDES), limit: (params[:per_page].presence || 50).to_i,
                                                                   page: (params[:page].presence || 1).to_i)
        rows = records.each_with_index.map { |q, i| list_row(q).merge(position: pagy.offset + i + 1) }
        render json: { data: rows,
                       meta: { page: pagy.page, per_page: pagy.limit, total: pagy.count, pages: pagy.pages, queue: queue.call } }
      end

      # GET /questions/:id
      def show
        render_detail(@question)
      end

      # POST /questions (multipart)
      def create
        question = Questions::Create.call(user: current_user, attrs: question_params)
        audit!('question.created', question, metadata: { status: question.status, version: question.current_version.version_number })
        render_detail(question, status: :created)
      end

      # PATCH /questions/:id
      def update
        service = Questions::Update.new(question: @question, user: current_user, attrs: question_params)
        question = service.call
        new_version = service.version_created? ? question.current_version.version_number : nil
        audit!('question.updated', question, changeset: service.changeset,
                                             metadata: { new_version: new_version, change_note: question.current_version.change_note })
        render_detail(question)
      end

      # DELETE /questions/:id
      def destroy
        Questions::Destroy.call(question: @question, user: current_user)
        audit!('question.deleted', @question, metadata: { id: @question.id })
        head :no_content
      end

      # GET /questions/:id/versions
      def versions
        list = @question.versions.includes(:created_by, :options, { question_image_attachment: :blob }).reorder(version_number: :desc)
        render json: { data: list.map do |v|
          QuestionVersionSerializer.new(v).as_json.merge(current: v.id == @question.current_version_id)
        end }
      end

      # GET /questions/:id/preview?version_id=
      def preview
        version = params[:version_id].present? ? @question.versions.find(params.expect(:version_id)) : @question.current_version
        payload = StudentQuestionSerializer.new(version, number: 1).as_json
        key = QuestionVersionSerializer.answer_key(version).merge(
          solution_text: version.solution_text, solution_image_url: FileUrl.for(version.solution_image, expires_in: 30.minutes)
        )
        render json: { data: payload, answer_key: key }
      end

      # GET /questions/:id/duplicates
      def duplicates
        version = @question.current_version
        matches = Questions::DuplicateFinder.call(text: [version.ocr_text, version.question_text], exclude_id: @question.id)
        render json: { data: matches.map { |m| { similarity: m.similarity, question: list_row(m.question) } } }
      end

      # POST /questions/ocr_preview  (multipart: image) -> { data: { status, ocr_text, suggestion } }
      # Reads the text of an image that is not saved yet, so the form can fill in the question as soon as the image is attached.
      def ocr_preview
        render json: { data: Questions::OcrPreview.call(file: params.expect(:image)) }
      end

      # POST /questions/:id/duplicate -> the new draft (without the question image, options and correct options)
      def duplicate
        copy = Questions::Duplicate.call(question: @question, user: current_user)
        audit!('question.duplicated', copy, metadata: { source_id: @question.id })
        render_detail(copy, status: :created)
      end

      # POST /questions/:id/ocr  (re-runs text extraction in the background)
      def ocr
        Questions::Access.assert_write!(current_user, @question.subject_id)
        @question.update!(ocr_status: 'pending')
        QuestionOcrJob.perform_later(@question.id, @question.current_version_id)
        audit!('question.ocr_requested', @question)
        render json: { data: list_row(@question) }, status: :accepted
      end

      def mark_ready
        change_status(:mark_ready, 'question.marked_ready')
      end

      # POST /questions/:id/flag_review { reason }
      def flag_review
        question = Questions::Lifecycle.flag_review(question: @question, user: current_user, reason: params[:reason])
        audit!('question.flagged_review', question, metadata: { reason: question.review_reason })
        render_detail(question)
      end

      def archive
        change_status(:archive, 'question.archived')
      end

      def unarchive
        change_status(:unarchive, 'question.unarchived')
      end

      # POST /questions/bulk_update { ids: [], changes: {} }
      def bulk_update
        result = Questions::BulkUpdate.call(user: current_user, ids: params.require(:ids), changes: params.require(:changes))
        audit!('question.bulk_updated', nil, metadata: { ids: result.updated_ids, changes: params[:changes].to_unsafe_h })
        render json: { data: { updated_ids: result.updated_ids, failed: result.failed } }
      end

      # POST /questions/bulk_delete { ids: [], archive_if_used: false }
      def bulk_delete
        result = Questions::BulkDestroy.call(user: current_user, ids: params.require(:ids),
                                             archive_if_used: ActiveModel::Type::Boolean.new.cast(params[:archive_if_used]))
        audit!('question.bulk_deleted', nil, metadata: { deleted_ids: result.deleted_ids, archived_ids: result.archived_ids })
        render json: { data: { deleted_ids: result.deleted_ids, archived_ids: result.archived_ids, failed: result.failed } }
      end

      # POST /questions/bulk_upload (multipart: files[] + shared defaults)
      def bulk_upload
        result = Questions::BulkUpload.call(user: current_user, files: params[:files], defaults: bulk_defaults)
        audit!('question.bulk_uploaded', nil, metadata: { upload_batch: result.upload_batch, count: result.created.size })
        render json: { data: { upload_batch: result.upload_batch, count: result.created.size, created: result.created } }, status: :created
      end

      # POST /questions/answer_key_import (multipart: file, optional upload_batch)
      def answer_key_import
        result = Questions::AnswerKeyImport.call(user: current_user, file: params[:file], upload_batch: params[:upload_batch])
        audit!('question.answer_key_imported', nil, metadata: { upload_batch: result.upload_batch, applied: result.applied })
        render json: { data: { upload_batch: result.upload_batch, applied: result.applied, total_rows: result.total_rows,
                               errors: result.errors } }
      end

      private

      def load_question
        # a teacher cannot reach a question of a subject they do not teach (404, as if it did not exist)
        @question = Questions::Access.visible(current_user, Question.all).find(params.expect(:id))
      end

      def question_params
        params.permit(*Questions::Input::PERMITTED)
      end

      def bulk_defaults
        params.permit(:topic_id, :nature, :answer_type, :difficulty, :option_mode, :display_mode, :option_count, :source, :year,
                      target_exam_ids: [], grade_ids: [], tags: [])
      end

      def list_row(question)
        QuestionSerializer.new(question, editable_subject_ids: editable_subject_ids).as_json
      end

      def truthy?(value)
        ActiveModel::Type::Boolean.new.cast(value) || false
      end

      def editable_subject_ids
        current_user.admin? ? nil : current_user.teacher_subjects.pluck(:subject_id)
      end

      def change_status(action, audit_action)
        question = Questions::Lifecycle.public_send(action, question: @question, user: current_user)
        audit!(audit_action, question, changeset: question.previous_changes.except('updated_at'))
        render_detail(question)
      end

      def render_detail(question, status: :ok)
        question = Question.includes(*LIST_INCLUDES, *DETAIL_INCLUDES).find(question.id)
        render json: { data: QuestionDetailSerializer.new(question, editable_subject_ids: editable_subject_ids).as_json }, status: status
      end
    end
  end
end
