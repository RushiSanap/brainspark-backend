require 'rails_helper'

RSpec.describe Questions::Create do
  let(:admin) { create(:user, :admin) }
  let(:topic) { create(:topic) }
  let(:exam) { create(:target_exam) }
  let(:base) { { topic_id: topic.id, target_exam_ids: [exam.id], correct_options: ['B'] } }

  def create_question(user: admin, **attrs)
    described_class.call(user: user, attrs: base.merge(attrs))
  end

  it 'creates the question, version 1 and points current_version at it' do
    question = create_question(question_image: tiny_png_upload, difficulty: 'hard', tags: %w[pyq neet], year: 2023, source: 'NEET 2023')
    expect(question).to have_attributes(status: 'draft', difficulty: 'hard', year: 2023, source: 'NEET 2023', tags: %w[pyq neet],
                                        subject_id: topic.chapter.section.subject_id, topic_id: topic.id, ocr_status: 'pending',
                                        created_by_id: admin.id)
    expect(question.versions.count).to eq(1)
    expect(question.current_version).to have_attributes(version_number: 1, correct_options: ['B'], created_by_id: admin.id)
    expect(question.target_exams).to eq([exam])
  end

  it 'keeps the untouched upload in original_image and a processed copy in question_image' do
    upload = vips_available? ? boxed_png_upload(width: 400, height: 300, box: [100, 80, 120, 60]) : tiny_png_upload
    question = create_question(question_image: upload)
    version = question.current_version
    expect(version.original_image).to be_attached
    expect(version.question_image).to be_attached
    expect(version.original_image.blob.download).to eq(File.binread(upload.path))
    expect(version.question_image.blob).not_to eq(version.original_image.blob) if vips_available?
  end

  it 'falls back to the original when image processing fails' do
    allow(Images::Processor).to receive(:call).and_return(nil)
    version = create_question(question_image: tiny_png_upload).current_version
    expect(version.question_image.blob).to eq(version.original_image.blob)
  end

  it 'enqueues OCR when there is an image, and marks image-less questions as unavailable' do
    expect { create_question(question_image: tiny_png_upload) }.to have_enqueued_job(QuestionOcrJob)
    expect { create_question(question_text: 'Typed question') }.not_to have_enqueued_job(QuestionOcrJob)
    expect(Question.last.ocr_status).to eq('unavailable')
  end

  it 'stores reference and solution images and separate options with images' do
    question = create_question(
      option_mode: 'separate', question_text: 'Pick', reference_images: [tiny_png_upload('ref1.png'), tiny_png_upload('ref2.png')],
      solution_image: tiny_png_upload('sol.png'), solution_text: 'Because',
      options: [{ label: 'A', body_text: 'one' }, { label: 'B', image: tiny_png_upload('b.png') }, { label: 'C', body_text: 'three' },
                { label: 'D', body_text: 'four' }]
    )
    version = question.current_version
    expect(version.reference_images.count).to eq(2)
    expect(version.solution_image).to be_attached
    expect(version.options.map(&:label)).to eq(%w[A B C D])
    expect(version.options.find { |o| o.label == 'B' }.image).to be_attached
  end

  describe 'status rules' do
    it 'saves an incomplete draft' do
      question = described_class.call(user: admin, attrs: { topic_id: topic.id })
      expect(question.status).to eq('draft')
      expect(question.current_version.correct_options).to eq([])
    end

    it 'refuses ready without a complete key' do
      expect { create_question(status: 'ready', correct_options: [], question_text: 'x') }
        .to raise_error(UnprocessableError, /exactly 1/)
    end

    it 'refuses ready without question content or a target exam' do
      expect { create_question(status: 'ready') }.to raise_error(UnprocessableError, /question image or question text/)
      expect { create_question(status: 'ready', question_text: 'x', target_exam_ids: []) }.to raise_error(UnprocessableError, /target exam/)
    end

    it 'creates a ready question with a complete key' do
      expect(create_question(status: 'ready', question_text: 'x')).to be_ready
    end

    it 'validates numerical answers' do
      expect { create_question(answer_type: 'numerical', status: 'ready', question_text: 'x', correct_options: []) }
        .to raise_error(UnprocessableError, /numerical answer/)
      question = create_question(answer_type: 'numerical', status: 'ready', question_text: 'x', correct_options: [], numeric_min: '2',
                                 numeric_max: '2.5')
      expect(question.current_version).to have_attributes(numeric_min: 2, numeric_max: 2.5, correct_options: [])
      expect do
        create_question(answer_type: 'numerical', numeric_min: '5', numeric_max: '1')
      end.to raise_error(UnprocessableError, /must not exceed/)
      expect { create_question(answer_type: 'numerical', numeric_answer: 'abc') }.to raise_error(UnprocessableError, /number/)
    end

    it 'allows subjective questions to be saved ready (but not usable in exams)' do
      question = create_question(nature: 'subjective', status: 'ready', question_text: 'Explain', correct_options: [],
                                 model_answer: 'Because')
      expect(question).to have_attributes(answer_type: 'subjective', status: 'ready')
      expect(Question.usable_in_exams).not_to include(question)
    end

    it 'rejects statuses other than draft or ready' do
      expect { create_question(status: 'archived') }.to raise_error(UnprocessableError, /draft or ready/)
    end

    it 'requires separate options for ready questions in separate mode' do
      expect { create_question(status: 'ready', option_mode: 'separate', question_text: 'x') }
        .to raise_error(UnprocessableError, /Add text or an image for option A, B, C, D/)
    end
  end

  describe 'validation' do
    it 'needs an existing active topic' do
      expect { described_class.call(user: admin, attrs: {}) }.to raise_error(UnprocessableError, /topic_id is required/)
      expect { create_question(topic_id: 0) }.to raise_error(UnprocessableError, /Topic not found/)
      topic.chapter.update!(archived_at: Time.current)
      expect { create_question }.to raise_error(UnprocessableError, /archived/)
    end

    it 'rejects mismatched nature and answer type and unknown target exams' do
      expect { create_question(nature: 'subjective', answer_type: 'single') }.to raise_error(ActiveRecord::RecordInvalid)
      expect { create_question(target_exam_ids: [0]) }.to raise_error(UnprocessableError, /Unknown target exam/)
      expect { create_question(grade_ids: [0]) }.to raise_error(UnprocessableError, /Unknown class/)
    end

    it 'rejects files that are not images, whatever the client says' do
      fake = text_upload('hello', name: 'q.png', type: 'image/png')
      expect { create_question(question_image: fake) }.to raise_error(UnprocessableError, /PNG, JPEG, WebP or GIF/)
      expect(Question.count).to eq(0)
    end

    it 'does not leave a half-created question behind on failure' do
      expect { create_question(target_exam_ids: [0]) }.to raise_error(UnprocessableError)
      expect(Question.count + QuestionVersion.count).to eq(0)
    end

    it 'ignores a client supplied batch tag' do
      expect(create_question(tags: ['batch:abc', 'real']).tags).to eq(['real'])
    end
  end

  describe 'teachers' do
    let(:teacher) { create(:user, :teacher) }

    it 'may create only in assigned subjects' do
      expect { create_question(user: teacher) }.to raise_error(CanCan::AccessDenied)
      teacher.teacher_subjects.create!(subject: topic.chapter.section.subject)
      expect(create_question(user: teacher).created_by).to eq(teacher)
    end
  end
end
