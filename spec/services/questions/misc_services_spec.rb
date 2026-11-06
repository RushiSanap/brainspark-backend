# rubocop:disable RSpec/DescribeClass, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Question helper services' do
  let(:admin) { create(:user, :admin) }

  describe Questions::UsageTracker do
    it 'increments usage_count and sets last_used_at once per id' do
      a = create(:question)
      b = create(:question)
      c = create(:question)
      at = Time.zone.parse('2026-10-01 10:00')
      expect(described_class.record_exam_use(question_ids: [a.id, a.id, b.id], at: at)).to eq(2)
      expect(a.reload).to have_attributes(usage_count: 1, last_used_at: at)
      expect(b.reload.usage_count).to eq(1)
      expect(c.reload).to have_attributes(usage_count: 0, last_used_at: nil)
      described_class.record_exam_use(question_ids: [a.id])
      expect(a.reload.usage_count).to eq(2)
    end

    it 'ignores empty input' do
      expect(described_class.record_exam_use(question_ids: [])).to eq(0)
    end
  end

  describe Questions::DuplicateFinder do
    let(:stem) { 'Which of the following algae is used as a source of agar and grows in the sea water' }

    def with_text(text, ocr: false)
      question = create(:question, question_text: ocr ? nil : text)
      question.current_version.update!(ocr_text: text) if ocr
      question
    end

    it 'returns similar questions with their score, best first, and skips unrelated and archived ones' do
      near = with_text("#{stem} of the Indian ocean coast")
      nearer = with_text(stem, ocr: true)
      with_text('A completely different question about triangles and angles of a polygon')
      with_text(stem).update!(status: 'archived')

      matches = described_class.call(text: stem)
      expect(matches.map(&:question)).to eq([nearer, near])
      expect(matches.first.similarity).to be >= 0.99
      expect(matches.last.similarity).to be_between(0.5, 1.0)
    end

    it 'accepts several texts (OCR and typed) and keeps the best score per question' do
      match = with_text("#{stem} of the Indian ocean coast")
      matches = described_class.call(text: ['unrelated words that match nothing at all', stem])
      expect(matches.map(&:question)).to eq([match])
    end

    it 'excludes the given question and ignores very short text' do
      only = with_text(stem)
      expect(described_class.call(text: stem, exclude_id: only.id)).to be_empty
      expect(described_class.call(text: 'short')).to be_empty
    end
  end

  describe Questions::TaggingQueue do
    let(:topic) { create(:topic) }
    let!(:first) { create(:question, topic: topic, created_by: admin, tags: ['batch:b1']) }
    let!(:second) { create(:question, topic: topic, created_by: admin, tags: ['batch:b1']) }
    let!(:third) { create(:question, topic: topic, created_by: admin, tags: ['batch:b1']) }
    let!(:other) { create(:question, topic: topic, created_by: create(:user, :admin), tags: ['batch:b2']) }

    it 'defaults to the first draft and reports its neighbours' do
      info = described_class.new(user: admin, upload_batch: 'b1').call
      expect(info).to eq(total: 3, current_id: first.id, position: 1, previous_id: nil, next_id: second.id)
    end

    it 'locates a given draft in the middle of the queue' do
      info = described_class.new(user: admin, upload_batch: 'b1', current_id: second.id).call
      expect(info).to include(position: 2, previous_id: first.id, next_id: third.id)
    end

    it 'still points at the neighbours when the current question just left the queue' do
      second.update!(status: 'ready')
      info = described_class.new(user: admin, upload_batch: 'b1', current_id: second.id).call
      expect(info).to include(total: 2, position: 2, previous_id: first.id, next_id: third.id)
    end

    it 'is one upload of one person' do
      expect(described_class.new(user: admin, upload_batch: nil).scope).to be_empty
      expect(described_class.new(user: admin, upload_batch: 'b1').scope.pluck(:id)).to eq([first.id, second.id, third.id])
      expect(described_class.new(user: admin, upload_batch: 'b2').scope).to be_empty
      expect(described_class.new(user: admin, upload_batch: 'b2', uploader_id: other.created_by_id).scope.pluck(:id)).to eq([other.id])
    end

    it 'ignores uploader_id for a teacher' do
      teacher = create(:user, :teacher)
      expect(described_class.new(user: teacher, upload_batch: 'b2', uploader_id: other.created_by_id).scope).to be_empty
    end

    it 'holds the rows of a template upload only until they are decided' do
      QuestionUpload.create!(user: admin, token: 't1', kind: 'template')
      held = create(:question, status: 'imported', created_by: admin, tags: ['batch:t1'])
      create(:question, status: 'draft', created_by: admin, tags: ['batch:t1'])
      create(:question, status: 'ready', created_by: admin, tags: ['batch:t1'])
      expect(described_class.new(user: admin, upload_batch: 't1').scope.pluck(:id)).to eq([held.id])
    end

    it 'handles an empty queue' do
      info = described_class.new(user: admin, upload_batch: 'none').call
      expect(info).to eq(total: 0, current_id: nil, position: nil, previous_id: nil, next_id: nil)
    end
  end

  describe Questions::RunOcr do
    let(:question) { Questions::Create.call(user: admin, attrs: { topic_id: create(:topic).id, question_image: tiny_png_upload }) }
    let(:version) { question.current_version }

    it 'stores the text, suggests a question_text and marks the question done' do
      text = "1. What is x^2 when x = 3?\n(A) 6\n(B) 9\n(C) 12\n(D) 3/4"
      allow(Ocr::Extractor).to receive(:call).and_return(Ocr::Extractor::Result.new(status: :done, text: text))
      described_class.call(version: version)
      expect(version.reload).to have_attributes(ocr_text: text, question_text: 'What is x^{2} when x = 3?')
      expect(question.reload.ocr_status).to eq('done')
      expect(described_class.suggestion(version)[:options].last).to eq(label: 'D', body_text: '\frac{3}{4}')
    end

    it 'never overwrites question_text the admin already typed' do
      version.update!(question_text: 'Typed by admin')
      allow(Ocr::Extractor).to receive(:call).and_return(Ocr::Extractor::Result.new(status: :done, text: 'Something else'))
      described_class.call(version: version)
      expect(version.reload).to have_attributes(question_text: 'Typed by admin', ocr_text: 'Something else')
    end

    it 'records unavailable and failed outcomes' do
      allow(Ocr::Extractor).to receive(:call).and_return(Ocr::Extractor::Result.new(status: :unavailable))
      described_class.call(version: version)
      expect(question.reload.ocr_status).to eq('unavailable')

      allow(Ocr::Extractor).to receive(:call).and_return(Ocr::Extractor::Result.new(status: :failed, error: 'x'))
      described_class.call(version: version)
      expect(question.reload.ocr_status).to eq('failed')
    end

    it 'does not change the status of the question when a stale version is processed' do
      old = version
      Questions::Update.call(question: question, user: admin, attrs: { correct_options: ['B'] })
      question.update_columns(ocr_status: 'pending') # rubocop:disable Rails/SkipsModelValidations
      allow(Ocr::Extractor).to receive(:call).and_return(Ocr::Extractor::Result.new(status: :done, text: 't'))
      described_class.call(version: old)
      expect(question.reload.ocr_status).to eq('pending')
    end
  end

  describe QuestionOcrJob do
    it 'runs OCR for the given version' do
      question = create(:question, with_image: true)
      allow(Ocr::Extractor).to receive(:call).and_return(Ocr::Extractor::Result.new(status: :done, text: 'Read text'))
      described_class.perform_now(question.id, question.current_version_id)
      expect(question.current_version.reload.ocr_text).to eq('Read text')
      expect(question.reload.ocr_status).to eq('done')
    end

    it 'ignores questions that no longer exist' do
      expect { described_class.perform_now(0) }.not_to raise_error
    end
  end
end
# rubocop:enable RSpec/DescribeClass, RSpec/MultipleMemoizedHelpers
