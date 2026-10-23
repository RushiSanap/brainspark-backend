require 'rails_helper'

RSpec.describe Questions::AnswerKeyImport do
  let(:admin) { create(:user, :admin) }
  let(:topic) { create(:topic) }
  let(:exam) { create(:target_exam) }
  let(:batch) do
    Questions::BulkUpload.call(user: admin, files: Array.new(5) { |i| tiny_png_upload("q#{i}.png") },
                               defaults: { topic_id: topic.id, target_exam_ids: [exam.id] })
  end
  let(:questions) { Question.where(id: batch.created.pluck(:id)).order(:id).to_a }

  def csv(content) = text_upload(content, name: 'key.csv', type: 'text/csv')

  def import(content, **)
    described_class.call(user: admin, file: csv(content), upload_batch: batch.upload_batch, **)
  end

  it 'applies answers by upload order, parsing A, "A,C", AC, (B), digits and lowercase' do
    questions.last.update!(answer_type: 'multiple')
    result = import("sequence,answer\n1,A\n2,\"A,C\"\n3,(b)\n4,3\n5,AC\n")
    questions.each(&:reload)

    expect(result).to have_attributes(applied: 4, total_rows: 5)
    expect(result.errors.pluck(:sequence)).to eq([2]) # a single-correct question cannot take "A,C"
    expect(questions[0].current_version.correct_options).to eq(['A'])
    expect(questions[2].current_version.correct_options).to eq(['B'])
    expect(questions[3].current_version.correct_options).to eq(['C'])
    expect(questions[4].current_version.correct_options).to eq(%w[A C])
    expect(questions[1].current_version.correct_options).to eq([])
  end

  it 'reports a row error for each problem and still applies the good rows' do
    questions[1].update!(answer_type: 'multiple')
    result = import("sequence,answer\n1,A\n2,\"A,C\"\n3,AB\n4,Z\n9,A\nx,A\n1,B\n5,\n")
    expect(result.applied).to eq(2)
    errors = result.errors.to_h { |e| [e[:row], e[:error]] } # rubocop:disable Rails/DeprecatedActiveModelErrorsMethods
    expect(errors[4]).to include('exactly one')
    expect(errors[5]).to include('not one of')
    expect(errors[6]).to include('only 5 questions')
    expect(errors[7]).to include('whole number')
    expect(errors[8]).to include('more than once')
    expect(errors[9]).to include('Could not read')
  end

  it 'applies numerical answers to numerical questions' do
    questions.first.update!(answer_type: 'numerical')
    result = import("Sequence,Answer\n1,12.5\n2,B\n")
    expect(result.applied).to eq(2)
    expect(questions.first.reload.current_version.numeric_answer).to eq(12.5)
    expect(questions.second.reload.current_version.correct_options).to eq(['B'])

    questions[2].update!(answer_type: 'numerical')
    expect(import("sequence,answer\n3,abc\n").errors.first[:error]).to include('not a number')
  end

  it 'only touches drafts, and respects the answer count of the question' do
    questions[0].update!(status: 'ready')
    questions[1].current_version.update!(option_count: 2)
    result = import("sequence,answer\n1,A\n2,C\n")
    expect(result.applied).to eq(0)
    expect(result.errors.pluck(:error)).to match([/not a draft/, %r{not one of A/B}])
  end

  it 'reads XLSX files' do
    questions
    package = Axlsx::Package.new
    package.workbook.add_worksheet(name: 'key') do |sheet|
      sheet.add_row %w[sequence answer]
      sheet.add_row [1, 'D']
      sheet.add_row [2, 4]
    end
    file = Tempfile.new(['key', '.xlsx'])
    package.serialize(file.path)
    upload = Rack::Test::UploadedFile.new(file.path, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', true,
                                          original_filename: 'key.xlsx')

    result = described_class.call(user: admin, file: upload, upload_batch: batch.upload_batch)
    expect(result.applied).to eq(2)
    expect(questions[0].reload.current_version.correct_options).to eq(['D'])
    expect(questions[1].reload.current_version.correct_options).to eq(['D'])
  end

  it 'defaults to the latest batch of the current user' do
    questions
    result = described_class.call(user: admin, file: csv("sequence,answer\n1,B\n"))
    expect(result.upload_batch).to eq(batch.upload_batch)
    expect(result.applied).to eq(1)
  end

  it 'validates the file and the batch' do
    expect { described_class.call(user: admin, file: nil) }.to raise_error(UnprocessableError, /Attach/)
    expect { import("foo,bar\n1,2\n") }.to raise_error(UnprocessableError, /columns "sequence" and "answer"/)
    expect { described_class.call(user: admin, file: csv("sequence,answer\n1,A\n"), upload_batch: 'nope') }
      .to raise_error(UnprocessableError, /no questions/)
    expect do
      described_class.call(user: create(:user, :admin),
                           file: csv("sequence,answer\n1,A\n"))
    end.to raise_error(UnprocessableError, /No upload batch/)
  end

  it 'reports rows for subjects a teacher may not edit' do
    teacher = create(:user, :teacher)
    questions
    result = described_class.call(user: teacher, file: csv("sequence,answer\n1,A\n"), upload_batch: batch.upload_batch)
    expect(result.applied).to eq(0)
    expect(result.errors.first[:error]).to include('may not edit')
  end
end
