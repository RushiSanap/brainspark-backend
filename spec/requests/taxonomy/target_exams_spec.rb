require 'rails_helper'

RSpec.describe 'Target exams', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:student) { create(:user, :student) }

  it 'is readable by everyone signed in; students only see active exams' do
    active = create(:target_exam, name: 'NEET')
    create(:target_exam, name: 'Old', active: false)

    get '/api/v1/target_exams', headers: auth_headers(student)
    expect(json[:data].pluck(:id)).to eq([active.id])

    get '/api/v1/target_exams', headers: auth_headers(teacher)
    expect(json[:data].size).to eq(2)
    expect(json[:data].first.keys).to contain_exactly(:id, :name, :position, :active)
  end

  it 'lets the admin create, update, deactivate and reorder' do
    post '/api/v1/target_exams', params: { name: 'JEE Main' }, headers: auth_headers(admin)
    expect(response).to have_http_status(:created)
    a = json[:data][:id]
    expect(json[:data]).to include(name: 'JEE Main', active: true)
    post '/api/v1/target_exams', params: { name: 'CET' }, headers: auth_headers(admin)
    b = json[:data][:id]

    patch "/api/v1/target_exams/#{a}", params: { active: false, name: 'JEE Main 2026' }, headers: auth_headers(admin)
    expect(json[:data]).to include(name: 'JEE Main 2026', active: false)

    post '/api/v1/target_exams/reorder', params: { ids: [b, a] }, headers: auth_headers(admin)
    expect(json[:data].pluck(:id)).to eq([b, a])
    expect(AuditLog.where(action: %w[target_exam.created target_exam.updated target_exam.reordered]).count).to eq(4)
  end

  it 'has no code, and names are unique' do
    create(:target_exam, name: 'NEET')
    post '/api/v1/target_exams', params: { name: 'neet' }, headers: auth_headers(admin)
    expect(response).to have_http_status(422)
    post '/api/v1/target_exams', params: { name: 'Board', code: 'BRD' }, headers: auth_headers(admin)
    expect(response).to have_http_status(:created)
    expect(json[:data]).not_to have_key(:code)
  end

  it 'refuses writes from teachers and students' do
    post '/api/v1/target_exams', params: { name: 'X' }, headers: auth_headers(teacher)
    expect(response).to have_http_status(:forbidden)
    exam = create(:target_exam)
    patch "/api/v1/target_exams/#{exam.id}", params: { name: 'Y' }, headers: auth_headers(student)
    expect(response).to have_http_status(:forbidden)
    delete "/api/v1/target_exams/#{exam.id}", headers: auth_headers(teacher)
    expect(response).to have_http_status(:forbidden)
  end

  it 'deletes an unused exam but refuses one that tags questions (409)' do
    unused = create(:target_exam)
    delete "/api/v1/target_exams/#{unused.id}", headers: auth_headers(admin)
    expect(response).to have_http_status(:no_content)

    used = create(:target_exam)
    create(:question).target_exams << used
    delete "/api/v1/target_exams/#{used.id}", headers: auth_headers(admin)
    expect(response).to have_http_status(:conflict)
    expect(json[:errors].first).to include('inactive')
  end
end
