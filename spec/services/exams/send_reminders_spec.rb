# rubocop:disable Layout/LineLength
require 'rails_helper'

RSpec.describe Exams::SendReminders do
  let(:admin) { create(:user, :admin) }
  let(:now) { Time.zone.parse('2026-11-01 10:00:00') }
  let(:batch) { create(:batch) }
  let!(:students) { create_list(:student_user, 2, batch: batch) }

  def exam_starting_in(offset, **attrs)
    start = now + offset
    exam = create(:xb_exam, creator: admin, status: 'published', published_at: now - 3.days, window_start_at: start, window_end_at: start + 1.hour,
                            hard_login_at: start + 30.minutes, hard_end_at: start + 75.minutes, **attrs)
    students.each { |s| ExamStudent.create!(exam: exam, student: s) }
    exam
  end

  it 'sends the 24 hour reminder once per student' do
    exam = exam_starting_in(23.hours + 50.minutes)
    expect(described_class.call(now: now)).to eq(2)
    notes = Notification.where(kind: 'exam_reminder')
    expect(notes.pluck(:user_id)).to match_array(students.map(&:id))
    expect(notes.first.data).to eq('exam_id' => exam.id, 'window' => 'day_before')
    expect(notes.first.title).to include('starts in 24 hours')
    expect(described_class.call(now: now + 5.minutes)).to eq(0)
    expect(Notification.where(kind: 'exam_reminder').count).to eq(2)
    expect(exam.exam_students.pluck(:reminder_24h_sent_at).compact.size).to eq(2)
  end

  it 'sends the 1 hour reminder, also exactly once, and a later 1h run does not repeat the 24h one' do
    exam = exam_starting_in(55.minutes)
    expect(described_class.call(now: now)).to eq(2)
    expect(Notification.where(kind: 'exam_reminder').first.data['window']).to eq('hour_before')
    expect(exam.exam_students.pluck(:reminder_24h_sent_at).compact).to be_empty
    expect(described_class.call(now: now + 5.minutes)).to eq(0)
  end

  it 'sends both reminders over the life of an exam' do
    exam = exam_starting_in(24.hours)
    described_class.call(now: now)
    described_class.call(now: now + 23.hours + 5.minutes)
    expect(Notification.where(kind: 'exam_reminder').pluck(:user_id).tally.values).to eq([2, 2])
    expect(exam.exam_students.pluck(:reminder_1h_sent_at).compact.size).to eq(2)
  end

  it 'skips exams that are too far away, started, draft or cancelled' do
    exam_starting_in(3.days)
    exam_starting_in(-10.minutes)
    exam_starting_in(30.minutes, status: 'cancelled')
    draft = exam_starting_in(30.minutes)
    draft.update_columns(status: 'draft') # rubocop:disable Rails/SkipsModelValidations
    expect(described_class.call(now: now)).to eq(0)
  end

  it 'uses a student\'s own start override' do
    exam = exam_starting_in(5.days)
    exam.exam_students.find_by(student_id: students.first.id).update!(window_start_override_at: now + 40.minutes)
    expect(described_class.call(now: now)).to eq(1)
    expect(Notification.where(kind: 'exam_reminder').pluck(:user_id)).to eq([students.first.id])
  end

  it 'does not send a student a reminder twice when two runs overlap' do
    exam_starting_in(50.minutes)
    row = ExamStudent.first
    row.update!(reminder_1h_sent_at: now - 1.minute)
    expect(described_class.call(now: now)).to eq(1)
  end

  describe ExamReminderJob do
    it 'delegates to the service' do
      exam_starting_in(Time.current - now + 30.minutes)
      expect { described_class.perform_now }.to change { Notification.where(kind: 'exam_reminder').count }.by(2)
    end
  end
end
# rubocop:enable Layout/LineLength
