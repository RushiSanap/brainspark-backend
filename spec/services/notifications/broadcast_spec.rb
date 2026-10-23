require 'rails_helper'

RSpec.describe Notifications::Broadcast do
  let!(:with_email) { create(:user, email: 'a@example.com') }
  let!(:without_email) { create(:user) }

  it 'creates one in-app notification per user and queues emails only for users with an address' do
    count = nil
    expect do
      count = described_class.call(users: [with_email, without_email], kind: 'exam_scheduled', title: 'Exam', body: 'Soon',
                                   data: { exam_id: 3 })
    end.to have_enqueued_job(NotificationEmailJob).once
    expect(count).to eq(2)
    note = Notification.find_by!(user: with_email)
    expect(note).to have_attributes(kind: 'exam_scheduled', title: 'Exam', body: 'Soon', data: { 'exam_id' => 3 }, read_at: nil)
    expect(note.created_at).to be_present
    expect(Notification.where(user: without_email).count).to eq(1)
    expect(NotificationEmailJob).to have_been_enqueued.with(note.id)
  end

  it 'skips email when email: false' do
    expect do
      described_class.call(users: [with_email], kind: 'announcement', title: 'T', email: false)
    end.not_to have_enqueued_job(NotificationEmailJob)
    expect(Notification.count).to eq(1)
  end

  it 'accepts relations and handles more users than one slice' do
    stub_const("#{described_class}::SLICE", 1)
    expect(described_class.call(users: User.where(id: [with_email.id, without_email.id]), kind: 'k', title: 'T', email: false)).to eq(2)
    expect(Notification.count).to eq(2)
  end

  it 'emails parents without creating an in-app copy for them' do
    student = create(:student_user)
    student.student_profile.update!(parent_email: 'p@example.com')
    expect { described_class.call(users: [student], kind: 'result', title: 'T', body: 'B', email: false, parents: true) }
      .to have_enqueued_job(ParentEmailJob).with(student.id, 'result', 'T', 'B')
    expect(Notification.where(user: student).count).to eq(1)
  end

  it 'does nothing for an empty audience' do
    expect(described_class.call(users: [], kind: 'k', title: 'T')).to eq(0)
  end
end
