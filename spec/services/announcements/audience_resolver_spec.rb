require 'rails_helper'

# rubocop:disable RSpec/IndexedLet, RSpec/LetSetup, RSpec/MultipleMemoizedHelpers

RSpec.describe Announcements::AudienceResolver do
  let(:grade11) { create(:grade, level: 11) }
  let(:grade9) { create(:grade, level: 9) }
  let(:pune) { create(:location) }
  let(:mumbai) { create(:location) }
  let(:batch_a) { create(:batch, course: create(:course, location: pune, grade: grade11), batch_type: 'regular') }
  let(:batch_b) { create(:batch, course: create(:course, location: pune, grade: grade9)) }
  let(:batch_c) { create(:batch, course: create(:course, location: mumbai, grade: grade9)) }
  let!(:in_a) { create(:student_user, batch: batch_a) }
  let!(:in_b) { create(:student_user, batch: batch_b) }
  let!(:in_c) { create(:student_user, batch: batch_c) }
  let!(:inactive) { create(:student_user, batch: batch_a).tap { |u| u.update!(active: false) } }
  let!(:no_batch) { create(:user, role: 'student').tap(&:create_student_profile!) }

  def resolve(audience)
    described_class.call(audience: audience).pluck(:id)
  end

  it 'resolves everyone to all active students' do
    expect(resolve('all' => true)).to contain_exactly(in_a.id, in_b.id, in_c.id, no_batch.id)
    expect(resolve(all: true)).to include(in_a.id)
  end

  it 'resolves locations, grades and batches' do
    expect(resolve('location_ids' => [pune.id])).to contain_exactly(in_a.id, in_b.id)
    expect(resolve('grade_ids' => [grade9.id])).to contain_exactly(in_b.id, in_c.id)
    expect(resolve('batch_ids' => [batch_c.id])).to eq([in_c.id])
  end

  it 'unions several criteria without duplicates' do
    expect(resolve('location_ids' => [mumbai.id], 'batch_ids' => [batch_a.id],
                   'grade_ids' => [grade9.id])).to contain_exactly(in_a.id, in_b.id, in_c.id)
  end

  it 'returns nobody for an empty audience' do
    expect(resolve({})).to be_empty
    expect(resolve(nil)).to be_empty
  end

  it 'never includes teachers or admins' do
    create(:teacher_user)
    expect(described_class.call(audience: { 'all' => true }).pluck(:role).uniq).to eq(['student'])
  end
end

# rubocop:enable RSpec/IndexedLet, RSpec/LetSetup, RSpec/MultipleMemoizedHelpers
