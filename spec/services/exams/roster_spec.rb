# rubocop:disable RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Exam roster resolution and sync' do # rubocop:disable RSpec/DescribeClass
  let(:admin) { create(:user, :admin) }
  let(:grade) { create(:grade, level: 11) }
  let(:loc_a) { create(:location) }
  let(:loc_b) { create(:location) }
  let(:batch_a) { create(:batch, course: create(:course, location: loc_a, grade: grade), name: 'A') }
  let(:batch_b) { create(:batch, course: create(:course, location: loc_b, grade: grade), name: 'B') }
  let(:batch_other) { create(:batch, course: create(:course, location: loc_a, grade: create(:grade, level: 12)), name: 'C') }
  let(:exam) { create(:xb_exam, :scheduled, creator: admin) }
  let!(:s_a) { create(:student_user, batch: batch_a) }
  let!(:s_b) { create(:student_user, batch: batch_b) }
  let!(:s_other) { create(:student_user, batch: batch_other) }

  def assign(type, id, location_id = nil)
    exam.assignments.create!(assignable_type: type, assignable_id: id, location_id: location_id)
  end

  describe Exams::ResolveRoster do
    it 'merges class, batch and individual rows and removes duplicates' do
      assign('Grade', grade.id)
      assign('Batch', batch_a.id)
      assign('User', s_a.id)
      assign('User', s_other.id)
      result = described_class.call(exam: exam)
      expect(result.keys).to contain_exactly(s_a.id, s_b.id, s_other.id)
      expect(result[s_a.id]).to match_array(%w[grade batch individual])
      expect(result[s_b.id]).to eq(['grade'])
      expect(result[s_other.id]).to eq(['individual'])
    end

    it 'limits a class row by location' do
      assign('Grade', grade.id, loc_b.id)
      expect(described_class.call(exam: exam).keys).to eq([s_b.id])
    end

    it 'supports one class row per location' do
      assign('Grade', grade.id, loc_a.id)
      assign('Grade', grade.id, loc_b.id)
      expect(described_class.call(exam: exam).keys).to contain_exactly(s_a.id, s_b.id)
    end

    it 'skips inactive users and non-students, and can be limited to some batches' do
      assign('Batch', batch_a.id)
      assign('Batch', batch_b.id)
      s_a.update!(active: false)
      assign('User', admin.id)
      expect(described_class.call(exam: exam).keys).to eq([s_b.id])
      s_a.update!(active: true)
      expect(described_class.call(exam: exam, batch_ids: [batch_a.id]).keys).to eq([s_a.id])
    end

    it 'is empty without assignments' do
      expect(described_class.call(exam: exam)).to be_empty
    end
  end

  describe Exams::SyncRoster do
    before do
      exam.update!(status: 'published', published_at: Time.current)
      assign('Batch', batch_a.id)
    end

    it 'builds the roster of an exam from its assignments' do
      result = described_class.call(exam: exam)
      expect(result.added).to eq([s_a.id])
      expect(exam.exam_students.pluck(:student_id, :source)).to eq([[s_a.id, 'assignment']])
    end

    it 'marks individually assigned students as individual' do
      assign('User', s_other.id)
      described_class.call(exam: exam)
      expect(exam.exam_students.find_by(student_id: s_other.id).source).to eq('individual')
    end

    it 'is idempotent and keeps per-student overrides' do
      described_class.call(exam: exam)
      row = exam.exam_students.find_by(student_id: s_a.id)
      row.update!(compensatory_minutes: 15, hard_end_override_at: exam.hard_end_at + 30.minutes, allow_past_hard_end: true)
      assign('Batch', batch_b.id)
      result = described_class.call(exam: exam)
      expect(result.added).to eq([s_b.id])
      expect(row.reload).to have_attributes(compensatory_minutes: 15, allow_past_hard_end: true)
      expect(exam.exam_students.count).to eq(2)
      expect(described_class.call(exam: exam).added).to be_empty
    end

    it 'removes students that no longer match, but never one with an attempt or a manually added one' do
      assign('Batch', batch_b.id)
      described_class.call(exam: exam)
      Attempt.create!(exam: exam, student: s_b, started_at: Time.current, effective_end_at: 1.hour.from_now, base_duration_seconds: 3600)
      manual = ExamStudent.create!(exam: exam, student: s_other, source: 'retest')
      exam.assignments.destroy_all
      assign('Batch', batch_a.id)
      result = described_class.call(exam: exam)
      expect(result.removed).to eq([])
      s_a_row = exam.exam_students.find_by(student_id: s_a.id)
      expect(s_a_row).to be_present
      expect(exam.exam_students.pluck(:student_id)).to contain_exactly(s_a.id, s_b.id, manual.student_id)

      Attempt.delete_all
      expect(described_class.call(exam: exam).removed).to eq([s_b.id])
    end

    it 'does nothing for draft or cancelled exams' do
      exam.update!(status: 'draft')
      expect(described_class.call(exam: exam).added).to be_empty
      expect(exam.exam_students).to be_empty
    end

    it 'does not add students once the hard login time has passed' do
      exam.update_columns(window_start_at: 2.hours.ago, window_end_at: 1.hour.ago, hard_login_at: 90.minutes.ago, # rubocop:disable Rails/SkipsModelValidations
                          hard_end_at: 30.minutes.from_now)
      expect(described_class.call(exam: exam).added).to be_empty
    end

    describe 'for one student' do
      it 'adds a student who joined an assigned batch after scheduling and tells them' do
        newcomer = create(:student_user, batch: batch_a)
        result = described_class.call(student: newcomer)
        expect(result.added).to eq([exam.id])
        expect(exam.exam_students.pluck(:student_id)).to eq([newcomer.id])
        expect(Notification.where(user: newcomer, kind: 'exam_scheduled').count).to eq(1)
        described_class.call(student: newcomer)
        expect(Notification.where(user: newcomer).count).to eq(1)
      end

      it 'follows a student who moves batches, via class rows with location' do
        exam.assignments.destroy_all
        assign('Grade', grade.id, loc_a.id)
        mover = create(:student_user, batch: batch_b)
        described_class.call(student: mover)
        expect(exam.exam_students.where(student_id: mover.id)).to be_empty
        mover.student_profile.update!(batch: batch_a)
        described_class.call(student: mover)
        expect(exam.exam_students.where(student_id: mover.id)).to exist
        mover.student_profile.update!(batch: batch_b)
        described_class.call(student: mover)
        expect(exam.exam_students.where(student_id: mover.id)).to be_empty
      end

      it 'keeps a student with an attempt, ignores closed and draft exams, and drops deactivated students' do
        student = create(:student_user, batch: batch_a)
        described_class.call(student: student)
        Attempt.create!(exam: exam, student: student, started_at: Time.current, effective_end_at: 1.hour.from_now,
                        base_duration_seconds: 3600)
        student.student_profile.update!(batch: batch_b)
        described_class.call(student: student)
        expect(exam.exam_students.where(student_id: student.id)).to exist

        closed = create(:xb_exam, creator: admin, status: 'published', window_start_at: 3.days.ago, window_end_at: 3.days.ago + 1.hour,
                                  hard_login_at: 3.days.ago + 30.minutes, hard_end_at: 3.days.ago + 75.minutes)
        closed.assignments.create!(assignable_type: 'Batch', assignable_id: batch_b.id)
        draft = create(:xb_exam, :scheduled, creator: admin)
        draft.assignments.create!(assignable_type: 'Batch', assignable_id: batch_b.id)
        described_class.call(student: student)
        expect(closed.exam_students).to be_empty
        expect(draft.exam_students).to be_empty

        other = create(:student_user, batch: batch_a)
        described_class.call(student: other)
        other.update!(active: false)
        described_class.call(student: other)
        expect(exam.exam_students.where(student_id: other.id)).to be_empty
      end
    end

    it 'needs an exam or a student' do
      expect { described_class.call }.to raise_error(ArgumentError)
    end
  end
end
# rubocop:enable RSpec/MultipleMemoizedHelpers
