require 'rails_helper'

# rubocop:disable RSpec/IndexedLet

RSpec.describe Taxonomy::Access do
  let(:class11) { create(:grade, level: 11) }
  let(:class12) { create(:grade, level: 12) }
  let(:physics) { create(:subject, name: 'Physics') }
  let(:teacher) { create(:user, :teacher) }
  let(:admin) { create(:user, :admin) }

  def teach(subject, *grades)
    teacher.teacher_subjects.create!(subject: subject)
    grades.each do |grade|
      course = Course.find_or_create_by!(location: create(:location), grade: grade)
      TeacherBatch.create!(teacher: teacher, batch: create(:batch, course: course))
    end
  end

  before do
    Taxonomy::Save.call(record: physics, attributes: {}, grade_ids: [class11.id, class12.id])
  end

  it 'lets an admin manage everything' do
    access = described_class.new(admin)
    expect(access.pairs).to be_nil
    expect(access.can_manage?(physics.id, class12.id)).to be(true)
    expect(access.manageable_grade_ids(physics.id, [class11.id, class12.id])).to eq([class11.id, class12.id])
  end

  it 'gives a teacher the subjects they teach in the classes of their batches' do
    teach(physics, class11)
    access = described_class.new(teacher)
    expect(access.pairs).to eq(Set[[physics.id, class11.id]])
    expect(access.can_manage?(physics.id, class11.id)).to be(true)
    expect(access.can_manage?(physics.id, class12.id)).to be(false)
    expect(access.manageable_grade_ids(physics.id, [class11.id, class12.id])).to eq([class11.id])
    expect { access.assert!(physics.id, class12.id) }.to raise_error(CanCan::AccessDenied)
  end

  it 'needs both: a subject without a batch in the class, or a class without the subject, gives nothing' do
    teacher.teacher_subjects.create!(subject: physics)
    expect(described_class.new(teacher).pairs).to be_empty
    other = create(:user, :teacher)
    TeacherBatch.create!(teacher: other, batch: create(:batch, course: create(:course, grade: class11)))
    expect(described_class.new(other).pairs).to be_empty
  end

  it 'ignores a class the subject is not taught in' do
    class9 = create(:grade, level: 9)
    teach(physics, class9)
    expect(described_class.new(teacher).pairs).to be_empty
  end

  it 'gives students nothing' do
    expect(described_class.new(create(:user, :student)).pairs).to be_empty
  end

  it 'finds the subject and class of a section, chapter or topic' do
    section = create(:section, subject: physics, grade: class12)
    chapter = create(:chapter, section: section)
    topic = create(:topic, chapter: chapter)
    [section, chapter, topic].each { |r| expect(described_class.scope_of(r)).to eq([physics.id, class12.id]) }
    expect(described_class.scope_of(physics)).to be_nil
  end
end

# rubocop:enable RSpec/IndexedLet
