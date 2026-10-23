require 'rails_helper'

# rubocop:disable RSpec/MessageSpies

RSpec.describe Users::BulkUpload do
  let(:grade) { create(:grade, level: 11) }
  let(:pune) { create(:location, name: 'Pune') }
  let(:course) { create(:course, location: pune, grade: grade) }
  let!(:batch) { create(:batch, course: course, name: 'Batch A', batch_type: 'regular') }
  let(:header) do
    'name,username,password,roll_number,location,class,course,batch,parent_name,parent_mobile,parent_email,email,mobile,extra_time_percent'
  end

  before { create(:grade, level: 9) }

  def csv_file(*lines, name: 'students.csv')
    Rack::Test::UploadedFile.new(StringIO.new(([header] + lines).join("\n")), 'text/csv', original_filename: name)
  end

  def xlsx_file(rows)
    package = Axlsx::Package.new
    package.workbook.add_worksheet(name: 'Students') { |sheet| rows.each { |row| sheet.add_row(row) } }
    Rack::Test::UploadedFile.new(StringIO.new(package.to_stream.read), 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                                 original_filename: 'students.xlsx')
  end

  it 'creates students, generating usernames and passwords, and returns the plain credentials' do
    expect(Exams::SyncRoster).to receive(:call).twice
    result = described_class.call(
      file: csv_file('Aarav Sharma,,,12,Pune,Class 11,JEE Foundation,Batch A,Rakesh,9876543210,rakesh@example.com,,,15',
                     'Diya Patel,diya.p,secret99,13,pune,11,jee  foundation,batch a,,,,diya@example.com,9000000000,')
    )
    expect(result).to be_ok
    expect(result.users.size).to eq(2)
    first, second = result.users
    expect(first).to include(row: 2, name: 'Aarav Sharma', username: 'aarav12', roll_number: '12', batch_id: batch.id)
    expect(first[:password].length).to eq(8)
    expect(first[:batch]).to eq(batch.display_name)
    expect(second).to include(row: 3, username: 'diya.p', password: 'secret99')
    user = User.find(first[:id])
    expect(user.authenticate(first[:password])).to be_truthy
    expect(user.student_profile).to have_attributes(parent_name: 'Rakesh', parent_mobile: '9876543210', parent_email: 'rakesh@example.com',
                                                    extra_time_percent: 15, batch_id: batch.id)
    expect(user.student_profile.batch_enrollments.count).to eq(1)
    expect(User.find(second[:id])).to have_attributes(email: 'diya@example.com', mobile: '9000000000')
  end

  it 'guarantees unique generated usernames, within the file and against existing users' do
    create(:user, username: 'aarav12')
    result = described_class.call(file: csv_file('Aarav A,,,12,Pune,11,JEE Foundation,Batch A,,,,,,',
                                                 'Aarav B,,,12,Pune,11,JEE Foundation,Batch A,,,,,,'))
    # same roll twice in one batch is invalid, so use different rolls for the uniqueness check
    expect(result).not_to be_ok
    expect(result.row_errors.pluck(:row)).to eq([3])
    result = described_class.call(file: csv_file('Aarav A,,,12,Pune,11,JEE Foundation,Batch A,,,,,,',
                                                 'Aarav B,,,012,Pune,11,JEE Foundation,Batch A,,,,,,'))
    expect(result).to be_ok
    expect(result.users.pluck(:username)).to eq(%w[aarav12.2 aarav012])
  end

  it 'saves nothing and lists every row error when any row is invalid' do
    result = described_class.call(file: csv_file('Good One,,,1,Pune,11,JEE Foundation,Batch A,,,,,,',
                                                 ',,,2,Pune,11,JEE Foundation,Batch A,,,,,,',
                                                 'Bad Place,,,3,Nowhere,11,JEE Foundation,Batch A,,,,,,',
                                                 'Bad Class,,,4,Pune,13,JEE Foundation,Batch A,,,,,,',
                                                 'Not Offered,,,5,Pune,9,JEE Foundation,Batch A,,,,,,',
                                                 'Bad Batch,,,6,Pune,11,JEE Foundation,Zzz,,,,,,',
                                                 'Bad Mail,,,7,Pune,11,JEE Foundation,Batch A,,,not-mail,,,',
                                                 'Short Pw,,abc,8,Pune,11,JEE Foundation,Batch A,,,,,,',
                                                 'Bad Extra,,,9,Pune,11,JEE Foundation,Batch A,,,,,,abc'))
    expect(result).not_to be_ok
    expect(result.users).to eq([])
    expect(result.row_errors.pluck(:row)).to eq([3, 4, 5, 6, 7, 8, 9, 10])
    messages = result.row_errors.to_h { |e| [e[:row], e[:messages].join(' ')] }
    expect(messages[3]).to include('Name is required')
    expect(messages[4]).to include("Location 'Nowhere' was not found")
    expect(messages[5]).to include("Class '13'")
    expect(messages[6]).to include('Class 9 is not offered at Pune')
    expect(messages[7]).to include("Batch 'Zzz'")
    expect(messages[8]).to include('Parent email')
    expect(messages[9]).to include('at least 6')
    expect(messages[10]).to include('whole number')
    expect(User.where(role: 'student')).to be_empty
    expect(StudentProfile.count).to eq(0)
  end

  it 'reports duplicate usernames and rolls inside the file as row errors' do
    result = described_class.call(file: csv_file('A One,same,,1,Pune,11,JEE Foundation,Batch A,,,,,,',
                                                 'B Two,SAME,,2,Pune,11,JEE Foundation,Batch A,,,,,,',
                                                 'C Three,three,,1,Pune,11,JEE Foundation,Batch A,,,,,,'))
    expect(result.row_errors.map { |e| [e[:row], e[:messages]] }).to eq(
      [[3, ['Username has already been taken']], [4, ['Roll number has already been taken']]]
    )
    expect(User.where(role: 'student')).to be_empty
  end

  it 'validates only in dry-run mode and saves nothing' do
    expect(Exams::SyncRoster).not_to receive(:call)
    result = described_class.call(file: csv_file('Aarav,,,12,Pune,11,JEE Foundation,Batch A,,,,,,'), dry_run: true)
    expect(result).to be_ok
    expect(result.dry_run).to be(true)
    expect(result.users.first).to include(username: 'aarav12', name: 'Aarav')
    expect(result.users.first).not_to have_key(:password)
    expect(User.where(role: 'student')).to be_empty
    expect(described_class.call(file: csv_file(',,,12,Pune,11,JEE Foundation,Batch A,,,,,,'), dry_run: true)).not_to be_ok
  end

  it 'rejects inactive locations, classes and batches' do
    batch.update!(active: false)
    result = described_class.call(file: csv_file('Aarav,,,12,Pune,11,JEE Foundation,Batch A,,,,,,'))
    expect(result.row_errors.first[:messages]).to eq(["Batch 'Batch A' is inactive."])
  end

  it 'enrols into the hidden batch of a class without batches, whatever the batch column says' do
    plain = Organisation::SaveCourse.call(attrs: { location_id: pune.id, grade_id: create(:grade, level: 9).id, has_batches: false }).course
    result = described_class.call(file: csv_file('Nine A,,,1,Pune,9,,,,,,,,', 'Nine B,,,2,Pune,Class 9,x,Whatever,,,,,,'))
    expect(result).to be_ok
    expect(result.users.pluck(:batch_id).uniq).to eq([plain.default_batch.id])
    expect(result.users.first[:batch]).to eq('Pune · Class 9')
  end

  it 'asks for the batch type when the same batch name exists under several types' do
    course.update!(batch_types: %w[regular integrated])
    integrated = create(:batch, course: course, name: 'Batch A', batch_type: 'integrated')
    result = described_class.call(file: csv_file('Aarav,,,1,Pune,11,,Batch A,,,,,,'))
    expect(result.row_errors.first[:messages].first).to include('several batch types', 'Regular and Integrated')
    file = Rack::Test::UploadedFile.new(StringIO.new("name,location,class,batch_type,batch\nAarav,Pune,11,Integrated,Batch A"), 'text/csv',
                                       original_filename: 'a.csv')
    result = described_class.call(file: file)
    expect(result).to be_ok
    expect(result.users.first[:batch_id]).to eq(integrated.id)
  end

  it 'asks for a batch when the class has batches' do
    result = described_class.call(file: csv_file('Aarav,,,1,Pune,11,,,,,,,,'))
    expect(result.row_errors.first[:messages]).to eq(['Batch is required for Class 11 at Pune.'])
  end

  it 'reads XLSX files with numeric cells and flexible headers' do
    rows = [['Student Name', 'Roll No', 'Location', 'Grade', 'Course', 'Batch', 'Parent Mobile'],
            ['  Meera Joshi ', 21, ' PUNE ', 11, 'jee foundation', 'BATCH A', 9_822_000_000]]
    result = described_class.call(file: xlsx_file(rows))
    expect(result).to be_ok
    expect(result.users.first).to include(username: 'meera21', roll_number: '21')
    expect(User.find(result.users.first[:id]).student_profile.parent_mobile).to eq('9822000000')
  end

  it 'rejects bad files with a clear message' do
    expect { described_class.call(file: nil) }.to raise_error(UnprocessableError, /Choose a CSV/)
    empty = Rack::Test::UploadedFile.new(StringIO.new(''), 'text/csv', original_filename: 'a.csv')
    expect { described_class.call(file: empty) }.to raise_error(UnprocessableError, /empty/)
    nohead = Rack::Test::UploadedFile.new(StringIO.new("foo,bar\n1,2"), 'text/csv', original_filename: 'a.csv')
    expect do
      described_class.call(file: nohead)
    end.to raise_error(UnprocessableError, /Missing column\(s\): name, location, class/)
    only_header = csv_file
    expect { described_class.call(file: only_header) }.to raise_error(UnprocessableError, /no student rows/)
  end

  it 'skips blank lines but keeps spreadsheet row numbers' do
    result = described_class.call(file: csv_file('', ',,,,,,,,,,,,,', ',,,2,Pune,11,JEE Foundation,Batch A,,,,,,'))
    expect(result.row_errors.pluck(:row)).to eq([4])
  end
end

# rubocop:enable RSpec/MessageSpies
