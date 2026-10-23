require 'rails_helper'

RSpec.describe Announcements::VisibleTo do
  let(:batch) { create(:batch) }
  let(:student) { create(:student_user, batch: batch) }
  let(:author) { create(:user, :admin) }

  it 'matches the audience through the students batch, location and class' do
    course = batch.course
    by_batch = create(:announcement, author: author, audience: { 'batch_ids' => [batch.id] })
    by_location = create(:announcement, author: author, audience: { 'location_ids' => [course.location_id] })
    by_grade = create(:announcement, author: author, audience: { 'grade_ids' => [course.grade_id] })
    create(:announcement, author: author, audience: { 'batch_ids' => [batch.id + 1000] })
    expect(described_class.call(user: student).pluck(:id)).to contain_exactly(by_batch.id, by_location.id, by_grade.id)
  end

  it 'shows nothing audience-specific to a student without a batch' do
    loner = create(:user, role: 'student')
    loner.create_student_profile!
    create(:announcement, author: author, audience: { 'batch_ids' => [batch.id] })
    everyone = create(:announcement, author: author)
    expect(described_class.call(user: loner).pluck(:id)).to eq([everyone.id])
  end
end
