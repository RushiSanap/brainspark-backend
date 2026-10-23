require 'rails_helper'
require 'roo'

RSpec.describe 'Exports' do
  let!(:world) { AnalyticsWorld.tiny(absent: 1) }
  let(:exam) { world.exam }

  def sheet(bytes, name = nil)
    file = Tempfile.new(['export', '.xlsx'], binmode: true)
    file.write(bytes)
    file.flush
    xlsx = Roo::Excelx.new(file.path)
    name ? xlsx.sheet(name) : xlsx
  ensure
    file&.close
  end

  # Rows below the header row that starts with `first_header` (sheets have a title and a blank line above it).
  def table(xlsx, first_header)
    xlsx.parse(header_search: [first_header])
  end

  def rank_rows(**)
    AnalyticsRankRowSerializer.collection(Analytics::RankList.new(exam: exam, **).relation)
  end

  describe Exports::RankList do
    it 'writes one row per student with ranks, scores and text roll numbers' do
      xlsx = sheet(described_class.call(exam: exam, rows: rank_rows, format: 'xlsx'))
      expect(xlsx.sheets).to eq(['Rank list'])
      expect(xlsx.cell(1, 1)).to eq('Rank list - NEET Mock 11')
      rows = table(xlsx, 'Student')
      expect(rows.size).to eq(10)
      first = rows.find { |r| r['Student'] == 'Student 1' }
      expect(first).to include('Rank' => 1, 'Roll no.' => 'R001', 'Batch' => 'Batch A', 'Location' => 'Pune', 'Score' => 15,
                               'Max score' => 20, 'Score %' => 75, 'Status' => 'submitted')
      expect(rows.find { |r| r['Student'] == 'Student 7' }['Status']).to eq('auto_submitted')
    end

    it 'keeps leading zeros and neutralises formulas' do
      world.student(1).update!(name: '=HYPERLINK("http://evil","click")')
      world.student(1).student_profile.update!(roll_number: '007')
      xlsx = sheet(described_class.call(exam: exam, rows: rank_rows, format: 'xlsx'))
      cells = table(xlsx, 'Student').map { |r| [r['Student'], r['Roll no.']] }
      expect(cells).to include(["'=HYPERLINK(\"http://evil\",\"click\")", '007'])
    end

    it 'renders a PDF even for names outside Latin-1' do
      world.student(2).update!(name: 'Aarav Pāṭil 東京')
      pdf = described_class.call(exam: exam, rows: rank_rows, format: 'pdf')
      expect(pdf[0, 4]).to eq('%PDF')
      expect(pdf.bytesize).to be > 1000
    end
  end

  describe Exports::QuestionAnalytics do
    let(:question_level) { Analytics::ExamBreakdown.call(exam: exam, level: 'question') }

    it 'exports the question level with indices and option split' do
      xlsx = sheet(described_class.call(exam: exam, breakdown: question_level, format: 'xlsx'))
      rows = table(xlsx, 'Q')
      expect(rows.size).to eq(5)
      q3 = rows.find { |r| r['Q'] == 3 }
      expect(q3).to include('Part' => 'Physics', 'Chapter' => 'Optics', 'Attempted' => 7, 'Correct' => 2, 'Wrong' => 5, 'Skipped' => 3,
                            'Accuracy %' => 28.57, 'Difficulty index' => 0.2, 'Discrimination index' => 0.667, 'Weak' => 'yes',
                            'Flags' => 'most_wrong')
      expect(q3['Option split']).to eq('A:2 B:2 C:2 D:1 skipped:3')
      expect(rows.find { |r| r['Q'] == 5 }['Option split']).to eq('41:1 42:4')
    end

    it 'exports the chapter level as xlsx and every level as pdf' do
      chapters = Analytics::ExamBreakdown.call(exam: exam, level: 'chapter')
      xlsx = sheet(described_class.call(exam: exam, breakdown: chapters, format: 'xlsx'))
      rows = table(xlsx, 'Chapter')
      expect(rows.to_h { |r| [r['Chapter'], r['Accuracy %']] }).to eq('Kinematics' => 64.71, 'Optics' => 28.57, 'Organic' => 71.43)
      Analytics::ExamBreakdown::LEVELS.each do |level|
        data = Analytics::ExamBreakdown.call(exam: exam, level: level)
        expect(described_class.call(exam: exam, breakdown: data, format: 'pdf')[0, 4]).to eq('%PDF')
      end
    end
  end

  describe Exports::StudentList do
    it 'exports the absent list' do
      roster = Analytics::Roster.new(exam: exam)
      relation = roster.list('absent').select(Arel.sql(AnalyticsStudentRowSerializer::SELECT)).order('u.name')
      rows = AnalyticsStudentRowSerializer.collection(relation)
      xlsx = sheet(described_class.call(exam: exam, rows: rows, list: 'absent'))
      rows = table(xlsx, 'Student')
      expect(rows.size).to eq(1)
      expect(rows.first).to include('Status' => 'not_started', 'Batch' => 'Batch A')
    end
  end

  describe Exports::QuestionStudents do
    it 'exports xlsx and csv' do
      relation = Analytics::QuestionStudents.new(exam: exam, exam_question: world.eq(3), outcome: 'wrong').relation
      rows = AnalyticsDrilldownRowSerializer.collection(relation)
      csv = described_class.call(exam: exam, number: 3, rows: rows, format: 'csv')
      parsed = CSV.parse(csv, headers: true)
      expect(parsed.size).to eq(5)
      expect(parsed['Outcome'].uniq).to eq(['wrong'])
      xlsx = sheet(described_class.call(exam: exam, number: 3, rows: rows, format: 'xlsx'))
      expect(xlsx.sheets).to eq(['Q3'])
    end
  end

  describe Exports::BatchReport do
    it 'exports exams and chapters' do
      report = Analytics::BatchReport.call(access: Analytics::Access.new(world.admin), batch: world.batch(:a))
      xlsx = sheet(described_class.call(report: report))
      expect(xlsx.sheets).to eq(%w[Exams Chapters])
      exams = table(xlsx.sheet('Exams'), 'Exam')
      expect(exams.first).to include('Exam' => 'NEET Mock 11', 'Assigned' => 5, 'Attempted' => 4, 'Participants' => 4)
      chapters = table(xlsx.sheet('Chapters'), 'Chapter').to_h { |r| [r['Chapter'], r['Accuracy%']] }
      expect(chapters['Kinematics']).to eq(100.0)
    end
  end

  describe Exports::XlsxBuilder do
    it 'builds safe sheet names and file names' do
      expect(described_class.sheet_name('A/B:C?' * 10).size).to be <= 31
      expect(described_class.filename('NEET Mock #11', 'Rank List', 'xlsx')).to eq('neet-mock-11-rank-list.xlsx')
      expect(described_class.filename(nil, 'csv')).to eq('export.csv')
    end
  end
end
