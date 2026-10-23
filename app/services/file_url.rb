# Short-lived signed URLs for private files (question images, photos). Never hand out permanent links.
module FileUrl
  DEFAULT_TTL = 10.minutes

  def self.for(attached, expires_in: DEFAULT_TTL)
    return nil if attached.nil?
    return nil if attached.respond_to?(:attached?) && !attached.attached?

    ActiveStorage::Current.url_options = { host: base.host, port: base.port, protocol: base.scheme }
    attached.blob.url(expires_in: expires_in, disposition: :inline)
  end

  def self.base
    @base = nil if Rails.env.test?
    @base ||= URI.parse(ENV.fetch('APP_URL', 'http://localhost:3000'))
  end
end
