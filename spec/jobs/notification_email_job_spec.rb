require 'rails_helper'

RSpec.describe NotificationEmailJob do
  let(:user) { create(:user, email: 'asha@example.com', name: 'Asha') }
  let(:notification) { create(:notification, user: user, title: 'Physics test', body: "Monday 10am\nRoom 4") }

  it 'emails the notification and sets emailed_at' do
    expect { described_class.perform_now(notification.id) }.to change { ActionMailer::Base.deliveries.size }.by(1)
    mail = ActionMailer::Base.deliveries.last
    expect(mail.to).to eq(['asha@example.com'])
    expect(mail.subject).to eq('[BrainSpark] Physics test')
    expect(mail.text_part.body.to_s).to include('Hello Asha', 'Physics test', 'Monday 10am')
    expect(mail.html_part.body.to_s).to include('Physics test', 'Monday 10am')
    expect(notification.reload.emailed_at).to be_present
  end

  it 'uses MAIL_FROM as the sender' do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('MAIL_FROM', anything).and_return('Centre <centre@example.com>')
    described_class.perform_now(notification.id)
    expect(ActionMailer::Base.deliveries.last.from).to eq(['centre@example.com'])
  end

  it 'does not send twice' do
    described_class.perform_now(notification.id)
    expect { described_class.perform_now(notification.id) }.not_to(change { ActionMailer::Base.deliveries.size })
  end

  it 'escapes HTML in the body' do
    notification.update!(body: '<script>alert(1)</script>')
    described_class.perform_now(notification.id)
    expect(ActionMailer::Base.deliveries.last.html_part.body.to_s).not_to include('<script>')
  end

  it 'skips users without an email, inactive users and missing notifications' do
    user.update!(email: nil)
    expect { described_class.perform_now(notification.id) }.not_to(change { ActionMailer::Base.deliveries.size })
    expect(notification.reload.emailed_at).to be_nil
    user.update!(email: 'asha@example.com', active: false)
    expect { described_class.perform_now(notification.id) }.not_to(change { ActionMailer::Base.deliveries.size })
    expect { described_class.perform_now(0) }.not_to raise_error
  end

  it 'is queued by Notification.deliver for users with an email' do
    expect { Notification.deliver(user, kind: 'x', title: 'T') }.to have_enqueued_job(described_class)
    expect { Notification.deliver(user, kind: 'x', title: 'T', email: false) }.not_to have_enqueued_job(described_class)
  end
end
