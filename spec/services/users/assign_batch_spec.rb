require 'rails_helper'

RSpec.describe Users::AssignBatch do
  let(:grade) { create(:grade, level: 9) }
  let(:course) { create(:course, grade: grade) }
  let(:batch_a) { create(:batch, course: course, name: 'A') }
  let(:batch_b) { create(:batch, course: course, name: 'B') }
  let(:profile) { create(:user, role: 'student').create_student_profile! }

  it 'opens the first enrollment' do
    expect(described_class.call(profile: profile, batch: batch_a)).to be(true)
    expect(profile.batch_enrollments.pluck(:batch_id, :started_on, :ended_on)).to eq([[batch_a.id, Date.current, nil]])
  end

  it 'closes the open enrollment and opens another when the batch changes' do
    described_class.call(profile: profile, batch: batch_a, on: Date.new(2026, 4, 1))
    described_class.call(profile: profile, batch: batch_b, on: Date.new(2026, 9, 1))
    rows = profile.batch_enrollments.order(:id).pluck(:batch_id, :started_on, :ended_on)
    expect(rows).to eq([[batch_a.id, Date.new(2026, 4, 1), Date.new(2026, 9, 1)], [batch_b.id, Date.new(2026, 9, 1), nil]])
  end

  it 'is idempotent' do
    described_class.call(profile: profile, batch: batch_a)
    expect(described_class.call(profile: profile, batch: batch_a)).to be(false)
    expect(profile.batch_enrollments.count).to eq(1)
  end

  it 'repairs a missing open enrollment for a student who already has the batch' do
    profile.update!(batch: batch_a)
    expect(described_class.call(profile: profile, batch: batch_a)).to be(false)
    expect(profile.batch_enrollments.where(ended_on: nil).pluck(:batch_id)).to eq([batch_a.id])
  end

  it 'closes everything when the batch is removed' do
    described_class.call(profile: profile, batch: batch_a)
    expect(described_class.call(profile: profile, batch: nil)).to be(true)
    expect(profile.reload.batch).to be_nil
    expect(profile.batch_enrollments.where(ended_on: nil)).to be_empty
  end
end
