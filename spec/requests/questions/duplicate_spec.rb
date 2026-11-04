# rubocop:disable Layout/LineLength, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'POST /api/v1/questions/:id/duplicate', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:topic) { create(:topic) }
  let(:exam) { create(:target_exam) }
  let(:grade) { create(:grade, level: 11) }
  let!(:original) do
    question = Questions::Create.call(
      user: admin,
      attrs: { topic_id: topic.id, target_exam_ids: [exam.id], grade_ids: [grade.id], difficulty: 'hard', source: 'NEET 2023', year: 2023,
               tags: %w[pyq batch:abc], question_text: 'Which gas do plants take in?', question_image: tiny_png_upload,
               option_mode: 'separate', option_count: 4, correct_options: ['B'], solution_text: 'Photosynthesis',
               reference_images: [tiny_png_upload],
               options: [{ label: 'A', body_text: 'Oxygen' }, { label: 'B', body_text: 'Carbon dioxide' }, { label: 'C', body_text: 'Nitrogen' }, { label: 'D', body_text: 'Helium' }],
               status: 'ready' }
    )
    question.reload
  end

  def duplicate(as: admin)
    post "/api/v1/questions/#{original.id}/duplicate", headers: auth_headers(as)
  end

  it 'creates a draft with the same details but without the question image, the options and the correct options' do
    expect(original).to be_ready
    expect { duplicate }.to change(Question, :count).by(1)
    expect(response).to have_http_status(:created)
    copy = Question.find(json[:data][:id])
    expect(copy).not_to eq(original)
    expect(copy).to be_draft
    expect(copy).to have_attributes(topic_id: topic.id, difficulty: 'hard', source: 'NEET 2023', year: 2023, answer_type: 'single', created_by_id: admin.id)
    expect(copy.target_exam_ids).to eq([exam.id])
    expect(copy.grade_ids).to eq([grade.id])
    expect(copy.tags).to eq(%w[pyq]) # the upload batch marker is not carried over
    version = copy.current_version
    expect(version).to have_attributes(question_text: 'Which gas do plants take in?', option_mode: 'separate', option_count: 4, solution_text: 'Photosynthesis', correct_options: [], version_number: 1)
    expect(version.question_image).not_to be_attached
    expect(version.original_image).not_to be_attached
    expect(version.options).to be_empty
    expect(version.reference_images.count).to eq(1)
    expect(AuditLog.where(action: 'question.duplicated', auditable_id: copy.id)).to exist
  end

  it 'leaves the original untouched' do
    duplicate
    original.reload
    expect(original).to be_ready
    expect(original.current_version.options.count).to eq(4)
    expect(original.current_version.question_image).to be_attached
    expect(original.current_version.reference_images.count).to eq(1)
  end

  it 'lets a teacher copy a question of their own subject, and refuses another subject' do
    teacher.teacher_subjects.create!(subject: original.subject)
    duplicate(as: teacher)
    expect(response).to have_http_status(:created)
    expect(Question.find(json[:data][:id]).created_by_id).to eq(teacher.id)
    other = create(:user, :teacher)
    duplicate(as: other)
    expect(response).to have_http_status(:not_found)
  end

  it 'refuses a question whose topic is archived' do
    topic.update!(archived_at: Time.current)
    duplicate
    expect(response).to have_http_status(:unprocessable_content)
  end
end
# rubocop:enable Layout/LineLength, RSpec/MultipleMemoizedHelpers
