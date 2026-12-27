require 'rails_helper'

RSpec.describe PushNotificationJob do
  let(:batch) { create(:batch) }
  let(:student) { create(:eng_student, batch: batch) }
  let(:client) { instance_double(Push::FcmClient) }

  before do
    allow(Push::FcmClient).to receive_messages(configured?: true, new: client)
  end

  it 'sends to every device of the students and removes tokens FCM reports as unregistered' do
    live = DeviceToken.create!(user: student, token: 'live', platform: 'android')
    dead = DeviceToken.create!(user: student, token: 'dead', platform: 'android')
    expected = { title: 'Exam soon', body: 'Starts in 1 hour', data: { 'kind' => 'exam_reminder' }, image_url: nil }
    allow(client).to receive(:send_to).with('live', **expected).and_return(:sent)
    allow(client).to receive(:send_to).with('dead', **expected).and_return(:unregistered)

    described_class.perform_now([student.id], 'exam_reminder', 'Exam soon', 'Starts in 1 hour', {})

    expect(DeviceToken.exists?(live.id)).to be(true)
    expect(DeviceToken.exists?(dead.id)).to be(false)
  end

  it 'passes the image URL to every device send' do
    DeviceToken.create!(user: student, token: 'live', platform: 'android')
    allow(client).to receive(:send_to).and_return(:sent)
    described_class.perform_now([student.id], 'exam_reminder', 'x', 'y', {}, 'https://example.com/banner.png')
    expect(client).to have_received(:send_to).with('live', title: 'x', body: 'y', data: { 'kind' => 'exam_reminder' }, image_url: 'https://example.com/banner.png')
  end

  it 'does nothing when no service account is configured' do
    allow(Push::FcmClient).to receive(:configured?).and_return(false)
    DeviceToken.create!(user: student, token: 'live', platform: 'android')
    described_class.perform_now([student.id], 'exam_reminder', 'x', 'y', {})
    expect(Push::FcmClient).not_to have_received(:new)
  end

  it 'keeps going when one device fails' do
    DeviceToken.create!(user: student, token: 'bad', platform: 'android')
    DeviceToken.create!(user: student, token: 'good', platform: 'android')
    allow(client).to receive(:send_to).with('bad', any_args).and_raise(Push::FcmClient::Error, 'boom')
    allow(client).to receive(:send_to).with('good', any_args).and_return(:sent)
    expect { described_class.perform_now([student.id], 'exam_reminder', 'x', 'y', {}) }.not_to raise_error
    expect(client).to have_received(:send_to).with('good', any_args)
  end
end
