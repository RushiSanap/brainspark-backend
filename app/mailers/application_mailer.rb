class ApplicationMailer < ActionMailer::Base
  default from: -> { ENV.fetch('MAIL_FROM', 'BrainSpark <no-reply@brainspark.local>') }
  layout 'mailer'
end
