# Outgoing mail. The sender comes from MAIL_FROM (see ApplicationMailer).
#   production: set SMTP_ADDRESS (and SMTP_PORT, SMTP_USERNAME, SMTP_PASSWORD, SMTP_DOMAIN, SMTP_STARTTLS) to send real mail.
#   development: mails are kept in memory (:test delivery) unless SMTP_ADDRESS is set.
#   test: Rails' test environment already uses :test delivery.
unless Rails.env.test?
  if ENV['SMTP_ADDRESS'].present?
    Rails.application.config.action_mailer.delivery_method = :smtp
    Rails.application.config.action_mailer.smtp_settings = {
      address: ENV.fetch('SMTP_ADDRESS'),
      port: ENV.fetch('SMTP_PORT', 587).to_i,
      user_name: ENV['SMTP_USERNAME'].presence,
      password: ENV['SMTP_PASSWORD'].presence,
      domain: ENV['SMTP_DOMAIN'].presence,
      authentication: ENV['SMTP_USERNAME'].present? ? :plain : nil,
      enable_starttls_auto: ENV.fetch('SMTP_STARTTLS', 'true') == 'true'
    }.compact
  elsif Rails.env.development?
    Rails.application.config.action_mailer.delivery_method = :test
  end
end
