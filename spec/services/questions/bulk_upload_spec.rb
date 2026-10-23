require 'rails_helper'

RSpec.describe Questions::BulkUpload do
  let(:admin) { create(:user, :admin) }
  let(:topic) { create(:topic) }
  let(:exam) { create(:target_exam) }
  let(:defaults) { { topic_id: topic.id, target_exam_ids: [exam.id], difficulty: 'easy', tags: ['pyq'], source: 'NEET 2024', year: 2024 } }

  it 'creates one draft per file sharing the defaults and a batch token' do
    files = Array.new(3) { |i| tiny_png_upload("q#{i}.png") }
    result = described_class.call(user: admin, files: files, defaults: defaults)

    expect(result.created.pluck(:sequence)).to eq([1, 2, 3])
    expect(result.created.pluck(:filename)).to eq(%w[q0.png q1.png q2.png])
    questions = Question.where(id: result.created.pluck(:id)).order(:id)
    expect(questions.map(&:status).uniq).to eq(['draft'])
    expect(questions.map(&:difficulty).uniq).to eq(['easy'])
    expect(questions.map(&:source).uniq).to eq(['NEET 2024'])
    expect(questions.map { |q| q.target_exams.to_a }.uniq).to eq([[exam]])
    expect(questions.map { |q| q.current_version.question_image.attached? }.uniq).to eq([true])
    expect(questions.first.tags).to eq(['pyq', "batch:#{result.upload_batch}"])
    expect(result.upload_batch).to match(/\A[a-z0-9]{10}\z/)
  end

  it 'requires topic_id and at least one file' do
    expect do
      described_class.call(user: admin, files: [tiny_png_upload], defaults: {})
    end.to raise_error(UnprocessableError, /topic_id is required/)
    expect { described_class.call(user: admin, files: [], defaults: defaults) }.to raise_error(UnprocessableError, /at least one image/)
  end

  it 'creates nothing when any file is not an image' do
    files = [tiny_png_upload('ok.png'), text_upload('nope', name: 'bad.png', type: 'image/png')]
    expect { described_class.call(user: admin, files: files, defaults: defaults) }
      .to raise_error(UnprocessableError, /bad.png/)
    expect(Question.count).to eq(0)
  end

  it 'ignores a status or question content passed as defaults' do
    result = described_class.call(user: admin, files: [tiny_png_upload], defaults: defaults.merge(status: 'ready', question_text: 'x'))
    expect(Question.find(result.created.first[:id]).status).to eq('draft')
  end

  it 'enforces teacher subject assignment' do
    teacher = create(:user, :teacher)
    expect { described_class.call(user: teacher, files: [tiny_png_upload], defaults: defaults) }.to raise_error(CanCan::AccessDenied)
    expect(Question.count).to eq(0)
  end
end
