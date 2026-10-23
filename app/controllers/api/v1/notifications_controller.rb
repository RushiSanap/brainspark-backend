module Api
  module V1
    class NotificationsController < ApplicationController
      # GET /api/v1/notifications?unread=true&page=&per_page=
      def index
        scope = current_user.notifications.recent.order(id: :desc)
        scope = scope.unread if ActiveModel::Type::Boolean.new.cast(params[:unread])
        pagy, records = pagy(scope, limit: params[:per_page].presence&.to_i || Pagy::DEFAULT[:limit],
                                    page: params[:page].presence&.to_i || 1)
        render json: {
          data: NotificationSerializer.collection(records),
          meta: { page: pagy.page, per_page: pagy.limit, total: pagy.count, pages: pagy.pages, unread_count: unread_total }
        }
      end

      # GET /api/v1/notifications/unread_count
      def unread_count
        render json: { data: { unread_count: unread_total } }
      end

      # POST /api/v1/notifications/:id/read
      def read
        notification = current_user.notifications.find(params.expect(:id))
        notification.update!(read_at: Time.current) unless notification.read?
        render_data(notification, NotificationSerializer)
      end

      # POST /api/v1/notifications/read_all
      def read_all
        updated = current_user.notifications.unread.update_all(read_at: Time.current, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
        render json: { data: { updated: updated, unread_count: 0 } }
      end

      private

      def unread_total
        current_user.notifications.unread.count
      end
    end
  end
end
