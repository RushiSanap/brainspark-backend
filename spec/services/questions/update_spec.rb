# rubocop:disable Layout/LineLength
require 'rails_helper'

RSpec.describe Questions::Update do
  let(:admin) { create(:user, :admin) }
  let(:topic) { create(:topic) }
  let(:exam) { create(:target_exam) }
  let(:question) do
    Questions::Create.call(user: admin, attrs: { topic_id: topic.id, target_exam_ids: [exam.id], correct_options: ['A'],
                                                 question_image: tiny_png_upload, solution_image: tiny_png_upload('s.png'),
                                                 reference_images: [tiny_png_upload('r.png')], tags: ['one'], question_text: 'Stem' })
  end

  def update(attrs = nil, user: admin, **fields)
    service = described_class.new(question: question, user: user, attrs: attrs || fields)
    [service.call, service]
  end

  describe 'metadata-only changes' do
    it 'update the question and do not create a version' do
      other_topic = create(:topic)
      other_exam = create(:target_exam)
      updated, service = update(tags: %w[a b], difficulty: 'hard', source: 'JEE 2022', year: 2022, topic_id: other_topic.id,
                                target_exam_ids: [other_exam.id], grade_ids: [create(:grade).id])
      expect(updated).to have_attributes(tags: %w[a b], difficulty: 'hard', source: 'JEE 2022', year: 2022, topic_id: other_topic.id,
                                         chapter_id: other_topic.chapter_id, subject_id: other_topic.chapter.section.subject_id)
      expect(updated.target_exams).to eq([other_exam])
      expect(updated.grades.size).to eq(1)
      expect(updated.versions.count).to eq(1)
      expect(service.version_created?).to be(false)
      expect(service.changeset.keys).to include('difficulty', 'tags')
    end

    it 'keeps the hidden batch tag when tags are replaced' do
      question.update!(tags: ['batch:xyz', 'old'])
      expect(update(tags: ['new']).first.tags).to eq(%w[batch:xyz new])
    end

    it 'treats a re-sent identical form as a no-op (no version spam)' do
      updated, service = update(question_text: 'Stem', correct_options: ['A'], display_mode: 'image', option_mode: 'in_image', option_count: 4,
                                solution_text: '')
      expect(updated.versions.count).to eq(1)
      expect(service.version_created?).to be(false)
    end
  end

  describe 'content and key changes' do
    it 'create a new version, reuse the attachments and move current_version_id' do
      old = question.current_version
      updated, service = update({ correct_options: ['C'], solution_text: 'New solution', change_note: 'fixed key' })

      expect(service.version_created?).to be(true)
      expect(updated.versions.count).to eq(2)
      fresh = updated.current_version
      expect(fresh).to have_attributes(version_number: 2, correct_options: ['C'], solution_text: 'New solution', change_note: 'fixed key',
                                       created_by_id: admin.id, question_text: 'Stem')
      expect(fresh.question_image.blob).to eq(old.question_image.blob)
      expect(fresh.original_image.blob).to eq(old.original_image.blob)
      expect(fresh.solution_image.blob).to eq(old.solution_image.blob)
      expect(fresh.reference_images.map(&:blob)).to eq(old.reference_images.map(&:blob))
      expect(old.reload.correct_options).to eq(['A'])
      expect(updated.ocr_status).to eq('pending')
    end

    it 'replaces the image, resets OCR and enqueues the job' do
      old = question.current_version
      question.update_columns(ocr_status: 'done') # rubocop:disable Rails/SkipsModelValidations
      updated = nil
      expect { updated, = update(question_image: tiny_png_upload('new.png')) }.to have_enqueued_job(QuestionOcrJob)
      expect(updated.current_version.question_image.blob).not_to eq(old.question_image.blob)
      expect(updated.current_version.ocr_text).to be_nil
      expect(updated.ocr_status).to eq('pending')
      expect(old.reload.question_image).to be_attached
    end

    it 'carries the OCR text over when the image is unchanged and does not re-run OCR' do
      question.current_version.update!(ocr_text: 'some text')
      expect { update(correct_options: ['B']) }.not_to have_enqueued_job(QuestionOcrJob)
      expect(question.reload.current_version.ocr_text).to eq('some text')
    end

    it 'adds and removes reference images' do
      keep = tiny_png_upload('keep.png')
      updated, = update(reference_images: [keep])
      expect(updated.current_version.reference_images.count).to eq(2)
      first_id = updated.current_version.reference_images.first.id
      updated, = update(remove_reference_image_ids: [first_id])
      expect(updated.current_version.reference_images.count).to eq(1)
      expect(updated.versions.count).to eq(3)
    end

    it 'handles switching to separate options and re-using option images' do
      updated, = update(option_mode: 'separate',
                        options: [{ label: 'A', body_text: 'a', image: tiny_png_upload('a.png') }, { label: 'B', body_text: 'b' },
                                  { label: 'C', body_text: 'c' }, { label: 'D', body_text: 'd' }])
      expect(updated.current_version.options.size).to eq(4)
      first_blob = updated.current_version.options.first.image.blob

      updated, = update(options: [{ label: 'A', body_text: 'a2' }, { label: 'B', body_text: 'b' }, { label: 'C', body_text: 'c' },
                                  { label: 'D', body_text: 'd' }])
      expect(updated.versions.count).to eq(3)
      expect(updated.current_version.options.first).to have_attributes(body_text: 'a2')
      expect(updated.current_version.options.first.image.blob).to eq(first_blob)
    end

    it 'carries options over untouched when only another field changes' do
      update(option_mode: 'separate', options: %w[A B C D].map { |l| { label: l, body_text: l.downcase } })
      updated, = update(solution_text: 'x')
      expect(updated.current_version.options.map(&:body_text)).to eq(%w[a b c d])
    end

    it 'changing the answer type creates a version and clears the old key' do
      updated, = update(answer_type: 'numerical', numeric_answer: '7.5')
      expect(updated.current_version).to have_attributes(numeric_answer: 7.5, correct_options: [])
      expect(updated.answer_type).to eq('numerical')
    end

    it 'leaves the old version (the one exams reference) untouched' do
      old = question.current_version
      update(correct_options: ['D'])
      expect(question.reload.versions.find(old.id).correct_options).to eq(['A'])
      expect(question.current_version_id).not_to eq(old.id)
    end
  end

  describe 'status rules' do
    it 'refuses to make an incomplete question ready' do
      draft = Questions::Create.call(user: admin, attrs: { topic_id: topic.id, question_text: 'x' })
      expect { described_class.call(question: draft, user: admin, attrs: { status: 'ready' }) }
        .to raise_error(UnprocessableError, /exactly 1/)
      expect(draft.reload.status).to eq('draft')
    end

    it 'refuses a key change that makes a ready question incomplete unless it goes back to draft' do
      update(status: 'ready')
      expect { update(correct_options: []) }.to raise_error(UnprocessableError, /Set the status to draft/)
      expect(update(correct_options: [], status: 'draft').first).to be_draft
    end

    it 'validates option labels against option_count' do
      expect { update(correct_options: ['E']) }.to raise_error(UnprocessableError, /outside the 4 options/)
      expect(update(correct_options: ['E'], option_count: 5).first.current_version.correct_options).to eq(['E'])
    end

    it 'rejects archiving through PATCH and edits of status on archived questions' do
      expect { update(status: 'archived') }.to raise_error(UnprocessableError, /draft or ready/)
      question.update!(status: 'archived')
      expect { update(status: 'ready') }.to raise_error(UnprocessableError, /Unarchive/)
    end

    it 'clears the review reason when a flagged question is marked ready again' do
      update(status: 'ready')
      question.update!(status: 'needs_review', review_reason: 'wrong key')
      expect(update(status: 'ready').first).to have_attributes(status: 'ready', review_reason: nil)
    end
  end

  describe 'teachers' do
    let(:teacher) { create(:user, :teacher) }

    it 'may edit only questions in assigned subjects, and move only inside them' do
      expect { update({ difficulty: 'easy' }, user: teacher) }.to raise_error(CanCan::AccessDenied)

      teacher.teacher_subjects.create!(subject: question.subject)
      expect(update({ difficulty: 'easy' }, user: teacher).first.difficulty).to eq('easy')
      expect { update({ topic_id: create(:topic).id }, user: teacher) }.to raise_error(CanCan::AccessDenied)
    end
  end
end
# rubocop:enable Layout/LineLength
