module Api
  module V1
    module Student
      # Push tokens for the student's phone or browser. Sending the same token again only refreshes it.
      class DevicesController < BaseController
        # POST /student/devices  { token, platform: android | web }
        def create
          device = DeviceToken.find_or_initialize_by(token: params.require(:token))
          created = device.new_record?
          device.assign_attributes(user: current_user, platform: params.require(:platform), last_seen_at: Time.current)
          device.save!
          render json: { data: { id: device.id, platform: device.platform } }, status: created ? :created : :ok
        end
      end
    end
  end
end
