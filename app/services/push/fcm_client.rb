require 'base64'
require 'json'
require 'net/http'
require 'openssl'

module Push
  # Sends messages through Firebase Cloud Messaging (HTTP v1) using a service account.
  #   Push::FcmClient.new.send_to(token, title:, body:, data: {})  -> :sent | :unregistered
  # The service account file is named by FCM_SERVICE_ACCOUNT_PATH. Without it, `configured?` is false and nothing is sent.
  class FcmClient
    SCOPE = 'https://www.googleapis.com/auth/firebase.messaging'.freeze
    TOKEN_URI = URI('https://oauth2.googleapis.com/token').freeze
    SEND_HOST = 'https://fcm.googleapis.com'.freeze

    class Error < StandardError; end

    def self.configured? = ENV['FCM_SERVICE_ACCOUNT_PATH'].present?

    def initialize(credentials: nil)
      @credentials = credentials || load_credentials
    end

    def send_to(token, title:, body:, data: {}, image_url: nil)
      response = post_message(token, title: title, body: body, data: data, image_url: image_url)
      return :sent if response.is_a?(Net::HTTPSuccess)
      return :unregistered if unregistered?(response)

      raise Error, "FCM send failed (#{response.code}): #{response.body.to_s.first(300)}"
    end

    private

    def load_credentials
      path = ENV.fetch('FCM_SERVICE_ACCOUNT_PATH')
      JSON.parse(File.read(path)).tap do |creds|
        next if creds['client_email'].present? && creds['private_key'].present?

        raise Error, 'service account file is missing client_email or private_key'
      end
    end

    def post_message(token, title:, body:, data:, image_url: nil)
      uri = URI("#{SEND_HOST}/v1/projects/#{@credentials.fetch('project_id')}/messages:send")
      payload = {
        message: {
          token: token,
          # image is optional; FCM needs a public https URL
          notification: { title: title, body: body, image: image_url }.compact,
          # FCM data values must be strings
          data: data.transform_values(&:to_s),
          android: { priority: 'high' }
        }
      }
      request = Net::HTTP::Post.new(uri, 'Content-Type' => 'application/json', 'Authorization' => "Bearer #{access_token}")
      request.body = payload.to_json
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 10) { |http| http.request(request) }
    end

    def unregistered?(response)
      response.code.to_i == 404 || response.body.to_s.include?('UNREGISTERED')
    end

    # Exchanges a signed JWT for a short-lived access token (valid one hour).
    def access_token
      @access_token ||= begin
        now = Time.now.to_i
        claims = { iss: @credentials['client_email'], scope: SCOPE, aud: TOKEN_URI.to_s, iat: now, exp: now + 3600 }
        assertion = signed_jwt(claims)
        request = Net::HTTP::Post.new(TOKEN_URI)
        request.set_form_data(grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: assertion)
        response = Net::HTTP.start(TOKEN_URI.host, TOKEN_URI.port, use_ssl: true, open_timeout: 5, read_timeout: 10) { |http| http.request(request) }
        raise Error, "could not get an access token (#{response.code})" unless response.is_a?(Net::HTTPSuccess)

        JSON.parse(response.body).fetch('access_token')
      end
    end

    def signed_jwt(claims)
      header = base64url({ alg: 'RS256', typ: 'JWT' }.to_json)
      payload = base64url(claims.to_json)
      key = OpenSSL::PKey::RSA.new(@credentials['private_key'])
      signature = base64url(key.sign(OpenSSL::Digest.new('SHA256'), "#{header}.#{payload}"))
      "#{header}.#{payload}.#{signature}"
    end

    def base64url(data)
      Base64.urlsafe_encode64(data, padding: false)
    end
  end
end
