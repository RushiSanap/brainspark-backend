# Sends a push to every registered device of the given students. Tokens FCM reports as unregistered (app uninstalled,
# token expired) are deleted so they are not tried again. Does nothing when no service account is configured.
class PushNotificationJob < ApplicationJob
  queue_as :default

  def perform(user_ids, kind, title, body, data = {}, image_url = nil) # rubocop:disable Metrics/ParameterLists
    return unless Push::FcmClient.configured?

    client = Push::FcmClient.new
    DeviceToken.where(user_id: user_ids).find_each do |device|
      result = client.send_to(device.token, title: title, body: body.to_s, data: data.merge('kind' => kind), image_url: image_url)
      device.destroy! if result == :unregistered
    rescue Push::FcmClient::Error => e
      Rails.logger.warn("[push] device #{device.id}: #{e.message}")
    end
  end
end
