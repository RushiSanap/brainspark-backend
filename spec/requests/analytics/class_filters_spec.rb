# rubocop:disable RSpec/MultipleMemoizedHelpers
require 'rails_helper'

# grade_id (the class) on the analytics endpoints, and a teacher's view of the classes they teach.
RSpec.describe 'Class filter and teacher scoping', type: :request do
  let!(:world) { AnalyticsWorld.tiny(absent: 2) }
  let(:exam) { world.exam }
  let(:summary) { "/api/v1/exams/#{exam.id}/analytics/summary" }
  let(:pune_course) { world.batch(:a).course }
  let(:mumbai_course) { world.batch(:c).course }

  describe 'grade_id on the summary' do
    it 'filters by class and echoes it (both classes share one grade here, another grade matches nothing)' do
      get summary, headers: auth_headers(world.admin)
      everyone = json[:data][:scores][:participants]
      get summary, params: { grade_id: pune_course.grade_id }, headers: auth_headers(world.admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data][:filters]).to include(grade_id: pune_course.grade_id)
      expect(json[:data][:scores][:participants]).to eq(everyone)
      other_grade = create(:grade, level: 11)
      get summary, params: { grade_id: other_grade.id }, headers: auth_headers(world.admin)
      expect(json[:data][:scores][:participants]).to eq(0)
    end

    it 'takes a list of classes and echoes the list' do
      other_grade = create(:grade, level: 10)
      get summary, params: { grade_id: "#{pune_course.grade_id},#{other_grade.id}" }, headers: auth_headers(world.admin)
      expect(json[:data][:filters][:grade_id]).to contain_exactly(pune_course.grade_id, other_grade.id)
    end

    it 'returns 422 for a non-numeric or nested grade_id' do
      get summary, params: { grade_id: 'nine' }, headers: auth_headers(world.admin)
      expect(response).to have_http_status(:unprocessable_entity)
      get "#{summary}?grade_id[x]=1", headers: auth_headers(world.admin)
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe 'classes for a teacher' do
    let(:teacher) { auth_headers(world.teacher) }

    it 'lists only the classes that hold a batch they teach, and only that batch' do
      get '/api/v1/classes', headers: teacher
      expect(response).to have_http_status(:ok)
      courses = json[:data]
      expect(courses.pluck(:id)).to eq([pune_course.id])
      expect(courses.first[:batches].pluck(:id)).to eq([world.batch(:a).id])
    end

    it 'shows an admin every class and batch' do
      get '/api/v1/classes', headers: auth_headers(world.admin)
      ids = json[:data].pluck(:id)
      expect(ids).to include(pune_course.id, mumbai_course.id)
      expect(json[:data].find { |c| c[:id] == pune_course.id }[:batches].pluck(:id)).to include(world.batch(:a).id, world.batch(:b).id)
    end

    it 'forbids a class with no batch they teach, and shows one they teach with only its batch' do
      get "/api/v1/classes/#{mumbai_course.id}", headers: teacher
      expect(response).to have_http_status(:forbidden)
      get "/api/v1/classes/#{pune_course.id}", headers: teacher
      expect(response).to have_http_status(:ok)
      expect(json[:data][:batches].pluck(:id)).to eq([world.batch(:a).id])
    end

    it 'forbids the batch report of a batch they do not teach' do
      get "/api/v1/analytics/batches/#{world.batch(:b).id}", headers: teacher
      expect(response).to have_http_status(:forbidden)
    end
  end
end
# rubocop:enable RSpec/MultipleMemoizedHelpers
