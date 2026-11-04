module Api
  module V1
    class UsersController < ApplicationController
      CSV_TYPE = 'text/csv'.freeze
      PERMITTED = %i[role name username password email mobile active must_change_password roll_number date_of_birth gender parent_name
                     parent_mobile parent_email extra_time_percent notes batch_id also_teaches].freeze

      before_action :require_admin!
      before_action :set_user, only: %i[show update destroy reset_password enrollments]

      # GET /api/v1/users?role=&q=&batch_id=&course_id=&location_id=&grade_id=&active=&sort=&dir=&page=&per_page=
      def index
        render_page(Users::Search.call(params: params), UserListSerializer)
      end

      def show
        render_data(@user, UserSerializer)
      end

      # POST /api/v1/users  (JSON, or multipart when uploading `photo`)
      def create
        result = Users::Create.call(attrs: user_attributes, photo: params[:photo])
        audit!('users.create', result.user, changeset: result.changeset, metadata: { role: result.user.role })
        body = { data: UserSerializer.new(result.user.reload).as_json }
        body[:meta] = { generated_password: result.generated_password } if result.generated_password
        render json: body, status: :created
      end

      def update
        result = Users::Update.call(user: @user, attrs: user_attributes, photo: params[:photo],
                                    remove_photo: ActiveModel::Type::Boolean.new.cast(params[:remove_photo]))
        audit!('users.update', @user, changeset: result.changeset)
        render_data(result.user, UserSerializer)
      end

      # DELETE /api/v1/users/:id  -> deactivates (never deletes)
      def destroy
        changeset = Users::Deactivate.call(user: @user, actor: current_user)
        audit!('users.deactivate', @user, changeset: changeset)
        render_data(@user.reload, UserSerializer)
      end

      # POST /api/v1/users/:id/reset_password  { must_change_password: true|false, password: (optional) }
      def reset_password
        must_change = params.key?(:must_change_password) ? ActiveModel::Type::Boolean.new.cast(params[:must_change_password]) : true
        result = Users::ResetPassword.call(user: @user, must_change_password: must_change, password: params[:password])
        audit!('users.reset_password', @user, metadata: { must_change_password: must_change })
        render json: { data: { user_id: @user.id, username: @user.username, password: result.password,
                               must_change_password: must_change } }
      end

      # GET /api/v1/users/:id/enrollments
      def enrollments
        raise UnprocessableError, 'Only students have a batch history.' unless @user.student? && @user.student_profile

        rows = @user.student_profile.batch_enrollments.includes(batch: { course: %i[location grade] }).order(started_on: :desc, id: :desc)
        render json: { data: BatchEnrollmentSerializer.collection(rows) }
      end

      # GET /api/v1/users/bulk_upload_template  -> CSV file
      def bulk_upload_template
        send_data Users::BulkUploadTemplate.csv, type: CSV_TYPE, filename: 'brainspark-student-upload-template.csv',
                                                 disposition: 'attachment'
      end

      # POST /api/v1/users/bulk_upload  multipart: file (CSV/XLSX), dry_run (true|false)
      def bulk_upload
        dry_run = ActiveModel::Type::Boolean.new.cast(params[:dry_run]) || false
        result = Users::BulkUpload.call(file: params[:file], dry_run: dry_run)
        return render_bulk_errors(result) unless result.ok?

        audit_bulk(result) unless dry_run
        render json: { data: { dry_run: dry_run, total_rows: result.total_rows, created_count: dry_run ? 0 : result.users.size,
                               valid_count: result.users.size, users: result.users } }, status: dry_run ? :ok : :created
      end

      # POST /api/v1/users/credential_sheet  { format: 'xlsx'|'pdf', entries: [{ name, username, password, batch }] }
      def credential_sheet
        entries = params.permit(entries: %i[name username password batch])[:entries].to_a.map(&:to_h)
        sheet = Users::CredentialSheet.call(format: params[:format].presence || params[:file_format], entries: entries)
        audit!('users.credential_sheet', nil, metadata: { count: entries.size, format: sheet.filename.split('.').last })
        send_data sheet.content, type: sheet.content_type, filename: sheet.filename, disposition: 'attachment'
      end

      private

      def set_user
        @user = User.includes(student_profile: { batch: { course: %i[location grade] } }).find(params.expect(:id))
      end

      def user_attributes
        params.permit(*PERMITTED, subject_ids: [], batch_ids: []).to_h
      end

      def render_bulk_errors(result)
        count = result.row_errors.size
        summary = "#{count} of #{result.total_rows} #{'row'.pluralize(result.total_rows)} #{count == 1 ? 'has' : 'have'} errors."
        render json: { errors: ["#{summary} Nothing was saved. Fix the rows listed in row_errors and upload again."],
                       row_errors: result.row_errors, total_rows: result.total_rows }, status: :unprocessable_content
      end

      def audit_bulk(result)
        audit!('users.bulk_upload', nil, metadata: { count: result.users.size, filename: params.expect(:file).original_filename,
                                                     user_ids: result.users.pluck(:id) })
      end
    end
  end
end
