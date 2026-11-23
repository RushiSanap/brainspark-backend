require 'rails_helper'

RSpec.describe 'Student exam tree', type: :request do
  let!(:world) { AnalyticsWorld.tiny }
  let!(:exam) do
    world.add_exam(title: 'Chapter Test 3', creator: world.teacher, days_ago: 5, roster: [1, 2, 3, 4, 5],
                   outcomes: { 1 => %w[C C], 2 => %w[C W], 5 => %w[W W] })
  end

  def walk(nodes, &)
    nodes.each do |n|
      yield(n)
      walk(n[:children], &)
    end
  end

  it 'groups the answers subject > section > chapter > topic, and the totals add up' do
    get "/api/v1/analytics/students/#{world.student(1).id}/exams/#{exam.id}", headers: auth_headers(world.admin)
    expect(response).to have_http_status(:ok)
    data = json[:data]
    expect(data[:exam]).to include(id: exam.id, title: 'Chapter Test 3')
    expect(data[:levels]).to eq(%w[subject section chapter topic])
    expect(data[:totals][:attempted]).to eq(2)
    expect(data[:totals][:correct]).to eq(2)
    expect(data[:totals][:accuracy]).to eq(100.0)
    expect(data[:questions].size).to eq(data[:totals][:attempted])
    expect(data[:questions].pluck(:position)).to eq(data[:questions].pluck(:position).sort)
    # every level under a subject adds back to the subject's own count
    data[:nodes].each do |subject|
      expect(subject[:children].sum { |c| c[:attempted] }).to eq(subject[:attempted])
      expect(subject[:level]).to eq('subject')
    end
    leaves = []
    walk(data[:nodes]) { |n| leaves << n if n[:children].empty? }
    expect(leaves.all? { |l| l[:level] == 'topic' }).to be(true)
    expect(leaves.sum { |l| l[:attempted] }).to eq(data[:totals][:attempted])
  end

  it 'does not show an exam the teacher did not create' do
    other = world.add_exam(title: 'Other Teacher Test', creator: world.other_teacher, days_ago: 10, roster: [1], outcomes: { 1 => %w[C] })
    get "/api/v1/analytics/students/#{world.student(1).id}/exams/#{other.id}", headers: auth_headers(world.teacher)
    expect(response).to have_http_status(:not_found)
  end

  it 'splits an exam with several subjects into one subject per question subject' do
    neet = world.exam
    get "/api/v1/analytics/students/#{world.student(1).id}/exams/#{neet.id}", headers: auth_headers(world.admin)
    expect(response).to have_http_status(:ok)
    data = json[:data]
    names = data[:nodes].pluck(:name)
    expect(names).to include('Physics', 'Chemistry')
    expect(data[:nodes].sum { |n| n[:attempted] }).to eq(data[:totals][:attempted])
    data[:nodes].each do |subject|
      expect(subject[:children].sum { |c| c[:attempted] }).to eq(subject[:attempted])
    end
  end

  describe 'the question view' do
    let!(:exam) { world.exam }

    it 'returns the question with its options and the answer the student gave' do
      eq = exam.exam_questions.order(:position).first
      get "/api/v1/analytics/students/#{world.student(1).id}/exams/#{exam.id}/questions/#{eq.id}", headers: auth_headers(world.admin)
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data[:exam_question_id]).to eq(eq.id)
      expect(data[:answer]).to include(:outcome, :selected_options)
      expect(data[:question][:answer_key]).to include(:correct_options)
      expect(data[:question][:options]).to be_an(Array)
    end

    it 'refuses a question of another exam' do
      other = world.add_exam(title: 'Other Teacher Test', creator: world.other_teacher, days_ago: 10, roster: [1], outcomes: { 1 => %w[C] })
      eq = other.exam_questions.first
      get "/api/v1/analytics/students/#{world.student(1).id}/exams/#{exam.id}/questions/#{eq.id}", headers: auth_headers(world.admin)
      expect(response).to have_http_status(:not_found)
    end

    it 'returns several questions in exam order in one request' do
      ids = exam.exam_questions.order(:position).limit(2).pluck(:id)
      path = "/api/v1/analytics/students/#{world.student(1).id}/exams/#{exam.id}/questions"
      get path, params: { exam_question_ids: ids.reverse.join(',') }, headers: auth_headers(world.admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data].pluck(:exam_question_id)).to eq(ids)
      expect(json[:data].first[:question]).to include(:answer_key, :options)
    end
  end

  describe 'subjects across every exam' do
    it 'adds the subjects of every exam the student took, with correct and wrong counts' do
      get "/api/v1/analytics/students/#{world.student(1).id}/subjects", headers: auth_headers(world.admin)
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data[:totals][:attempted]).to eq(data[:subjects].sum { |s| s[:attempted] })
      expect(data[:totals][:correct]).to eq(data[:subjects].sum { |s| s[:correct] })
      data[:subjects].each { |s| expect(s[:wrong]).to eq(s[:attempted] - s[:correct]) }
    end
  end

  describe 'the tree across every exam' do
    it 'totals the answers of all exams, the same as the subjects' do
      get "/api/v1/analytics/students/#{world.student(1).id}/tree", headers: auth_headers(world.admin)
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data[:levels]).to eq(%w[subject section chapter topic])
      get "/api/v1/analytics/students/#{world.student(1).id}/subjects", headers: auth_headers(world.admin)
      expect(data[:totals][:attempted]).to eq(json[:data][:totals][:attempted])
      expect(data[:totals][:correct]).to eq(json[:data][:totals][:correct])
      expect(data[:nodes].sum { |n| n[:attempted] }).to eq(data[:totals][:attempted])
    end
  end

  describe 'progress of one subject across exams' do
    it 'gives the answers in that subject for each exam, in date order, and the subject total matches' do
      subject = world.exam.exam_questions.first.question.subject
      get "/api/v1/analytics/students/#{world.student(1).id}/progress", params: { level: 'subject', node_id: subject.id },
                                                                        headers: auth_headers(world.admin)
      expect(response).to have_http_status(:ok)
      points = json[:data]
      expect(points).not_to be_empty
      dates = points.pluck(:date)
      expect(dates).to eq(dates.sort)
      get "/api/v1/analytics/students/#{world.student(1).id}/subjects", headers: auth_headers(world.admin)
      row = json[:data][:subjects].find { |s| s[:id] == subject.id }
      expect(points.sum { |p| p[:attempted] }).to eq(row[:attempted])
    end

    it 'refuses an unknown level' do
      get "/api/v1/analytics/students/#{world.student(1).id}/progress", params: { level: 'question', node_id: 1 },
                                                                        headers: auth_headers(world.admin)
      expect(response).to have_http_status(:unprocessable_content)
    end
  end
end
