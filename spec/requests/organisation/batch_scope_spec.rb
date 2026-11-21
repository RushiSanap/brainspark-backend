require 'rails_helper'

# A teacher sees only the batches they teach (AnalyticsWorld: the teacher teaches batch A, in the Pune class with batch B).
RSpec.describe 'Batch and class lists by role', type: :request do
  let!(:world) { AnalyticsWorld.tiny(absent: 0) }
  let(:teacher) { auth_headers(world.teacher) }
  let(:admin) { auth_headers(world.admin) }
  let(:pune_course) { world.batch(:a).course }

  describe 'GET /api/v1/batches' do
    it 'lists only the batches a teacher teaches' do
      get '/api/v1/batches', headers: teacher
      expect(response).to have_http_status(:ok)
      expect(json[:data].pluck(:id)).to eq([world.batch(:a).id])
    end

    it 'lists every batch to an admin, unchanged' do
      get '/api/v1/batches', headers: admin
      expect(json[:data].pluck(:id)).to contain_exactly(world.batch(:a).id, world.batch(:b).id, world.batch(:c).id)
    end

    it 'narrows a teacher list by filters without widening it' do
      get '/api/v1/batches', params: { location_id: world.locations[:mumbai].id }, headers: teacher
      expect(json[:data]).to be_empty
    end
  end

  describe 'GET /api/v1/batches/:id' do
    it 'shows a teacher their own batch and forbids the others (403), with 404 for an unknown id' do
      get "/api/v1/batches/#{world.batch(:a).id}", headers: teacher
      expect(response).to have_http_status(:ok)
      get "/api/v1/batches/#{world.batch(:b).id}", headers: teacher
      expect(response).to have_http_status(:forbidden)
      get "/api/v1/batches/#{world.batch(:c).id}", headers: teacher
      expect(response).to have_http_status(:forbidden)
      get '/api/v1/batches/0', headers: teacher
      expect(response).to have_http_status(:not_found)
    end

    it 'shows an admin any batch, unchanged' do
      get "/api/v1/batches/#{world.batch(:b).id}", headers: admin
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(id: world.batch(:b).id, name: 'Batch B')
    end
  end

  describe 'class batch_names and batch_types for a teacher' do
    # update_columns: the lists are set directly so the spec does not depend on the class validations
    before { pune_course.update_columns(batch_names: ['Batch A', 'Batch B'], batch_types: %w[regular integrated]) } # rubocop:disable Rails/SkipsModelValidations

    it 'offers the names and types of the batches the teacher can see' do
      get "/api/v1/classes/#{pune_course.id}", headers: teacher
      expect(json[:data]).to include(batch_names: ['Batch A'], batch_types: ['regular'])
    end

    it 'offers every name and type to an admin, unchanged' do
      get "/api/v1/classes/#{pune_course.id}", headers: admin
      expect(json[:data]).to include(batch_names: ['Batch A', 'Batch B'], batch_types: %w[regular integrated])
    end
  end
end
