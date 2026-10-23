require 'rails_helper'

RSpec.describe NotificationMailer do
  let(:user) { create(:user, email: 'asha@example.com', name: 'Asha') }

  it 'builds a multipart notification email' do
    notification = create(:notification, user: user, title: 'Exam moved', body: 'Now on Tuesday')
    mail = described_class.notification_email(notification)
    expect(mail.to).to eq(['asha@example.com'])
    expect(mail.subject).to eq('[BrainSpark] Exam moved')
    expect(mail.multipart?).to be(true)
    expect(mail.text_part.body.to_s).to include('Now on Tuesday')
    expect(mail.html_part.body.to_s).to include('<p>Now on Tuesday</p>')
  end

  it 'sends from the default sender when MAIL_FROM is unset' do
    notification = create(:notification, user: user)
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('MAIL_FROM', anything) { |_, default| default }
    expect(described_class.notification_email(notification).from).to eq(['no-reply@brainspark.local'])
  end
end
