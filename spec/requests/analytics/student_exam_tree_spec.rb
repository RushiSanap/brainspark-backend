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
end
