module Api
  module V1
    class AnnouncementsController < ApplicationController
      before_action :require_staff!, only: %i[create update destroy]
      before_action :set_announcement, only: %i[update destroy]

      # GET /api/v1/announcements?scope=all&page=&per_page=
      # Students/teachers: current announcements for their audience. Admin: current ones. `scope=all` (admin/teacher):
      # every announcement for admins; own + visible ones for teachers (including scheduled and expired).
      def index
        scope = current_user.student? ? nil : params[:scope]
        relation = Announcements::VisibleTo.call(user: current_user, scope: scope)
        render_page(relation.includes(:author).order(Arel.sql('announcements.published_at DESC NULLS LAST'), id: :desc),
                    AnnouncementSerializer)
      end

      def show
        announcement = Announcement.find(params.expect(:id))
        visible = Announcements::VisibleTo.call(user: current_user, scope: 'all').exists?(announcement.id)
        raise ActiveRecord::RecordNotFound, "Couldn't find Announcement with 'id'=#{announcement.id}" unless visible

        render_data(announcement, AnnouncementSerializer)
      end

      # POST /api/v1/announcements
      #   { title, body, audience: { all: true } | { location_ids:, grade_ids:, batch_ids: }, published_at?, expires_at? }
      def create
        result = Announcements::Save.call(author: current_user, attrs: announcement_params)
        audit!('announcements.create', result.announcement, changeset: result.changeset, metadata: { notified: result.notified })
        render json: { data: AnnouncementSerializer.new(result.announcement).as_json, meta: { notified: result.notified } },
               status: :created
      end

      def update
        result = Announcements::Save.call(author: current_user, attrs: announcement_params, announcement: @announcement)
        audit!('announcements.update', @announcement, changeset: result.changeset)
        render_data(result.announcement, AnnouncementSerializer)
      end

      def destroy
        @announcement.destroy!
        audit!('announcements.delete', @announcement, changeset: { 'title' => [@announcement.title, nil] })
        head :no_content
      end

      private

      # Teachers can only change their own announcements.
      def set_announcement
        @announcement = Announcement.find(params.expect(:id))
        raise CanCan::AccessDenied if current_user.teacher? && @announcement.author_id != current_user.id
      end

      def announcement_params
        permitted = params.permit(:title, :body, :published_at, :expires_at).to_h
        audience = params.fetch(:audience, nil)
        permitted['audience'] = audience.to_unsafe_h if audience.respond_to?(:to_unsafe_h)
        permitted
      end
    end
  end
end
