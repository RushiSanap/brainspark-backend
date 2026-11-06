# rubocop:disable RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Which questions a teacher can see', type: :request do
  let(:teacher) { create(:user, :teacher) }
  let(:admin) { create(:user, :admin) }
  let(:physics) { create(:subject, name: 'Physics') }
  let(:biology) { create(:subject, name: 'Biology') }
  let(:physics_topic) { create(:topic, chapter: create(:chapter, section: create(:section, subject: physics))) }
  let(:biology_topic) { create(:topic, chapter: create(:chapter, section: create(:section, subject: biology))) }
  let!(:physics_ready) { create(:question, :ready, topic: physics_topic) }
  let!(:physics_draft) { create(:question, status: 'draft', subject: physics, topic: physics_ready.topic) }
  let!(:biology_ready) { create(:question, :ready, topic: biology_topic) }
  let!(:biology_draft) { create(:question, status: 'draft', subject: biology, topic: biology_ready.topic) }

  def ids = json[:data].pluck(:id)

  before { teacher.teacher_subjects.create!(subject: physics) }

  it 'lists only questions of their subjects, drafts included, whoever added them' do
    get '/api/v1/questions', headers: auth_headers(teacher)
    expect(ids).to contain_exactly(physics_ready.id, physics_draft.id)
  end

  it 'shows drafts of their subjects only on the draft filter' do
    get '/api/v1/questions', params: { status: ['draft'] }, headers: auth_headers(teacher)
    expect(ids).to eq([physics_draft.id])
  end

  it 'cannot widen the list by asking for another subject' do
    get '/api/v1/questions', params: { subject_id: biology.id }, headers: auth_headers(teacher)
    expect(ids).to be_empty
  end

  it 'counts the facets over their subjects only' do
    get '/api/v1/questions/facets', headers: auth_headers(teacher)
    expect(json[:data][:total]).to eq(2)
    expect(json[:data][:status]).to include(draft: 1, ready: 1)
  end

  it 'answers 404 for a question of another subject' do
    get "/api/v1/questions/#{biology_draft.id}", headers: auth_headers(teacher)
    expect(response).to have_http_status(:not_found)
    get "/api/v1/questions/#{physics_draft.id}", headers: auth_headers(teacher)
    expect(response).to have_http_status(:ok)
  end

  it 'sees nothing before any subject is assigned' do
    get '/api/v1/questions', headers: auth_headers(create(:user, :teacher))
    expect(ids).to be_empty
  end

  it 'keeps the review queue to their own questions of their subjects' do
    [physics_draft, biology_draft].each { |q| q.update!(created_by: teacher, tags: ['batch:b1']) }
    get '/api/v1/questions/tagging_queue', params: { upload_batch: 'b1' }, headers: auth_headers(teacher)
    expect(ids).to eq([physics_draft.id])
  end

  it 'lets an admin see every subject, an admin who teaches included' do
    admin.update!(also_teaches: true)
    admin.teacher_subjects.create!(subject: physics)
    get '/api/v1/questions', headers: auth_headers(admin)
    expect(ids).to contain_exactly(physics_ready.id, physics_draft.id, biology_ready.id, biology_draft.id)
  end
end
# rubocop:enable RSpec/MultipleMemoizedHelpers
