require 'rails_helper'

RSpec.describe 'POST /api/v1/questions/bulk_delete', type: :request do
  let(:admin) { create(:user, :admin) }
  let!(:unused) { create_list(:question, 2, status: 'draft') }
  let!(:used) { create(:question, status: 'archived', usage_count: 3) }
  let!(:ready) { create(:question, :ready) }

  def post_delete(user, body)
    post '/api/v1/questions/bulk_delete', params: body, headers: auth_headers(user), as: :json
  end

  it 'deletes unused questions and refuses used ones with a reason' do
    post_delete(admin, { ids: unused.map(&:id) + [used.id] })

    expect(response).to have_http_status(:ok)
    expect(json[:data][:deleted_ids]).to match_array(unused.map(&:id))
    expect(json[:data][:failed]).to contain_exactly(a_hash_including(id: used.id, reason: 'in_use'))
    expect(Question.where(id: unused.map(&:id))).to be_empty
    expect(Question.exists?(used.id)).to be(true)
  end

  it 'deletes an unused Ready question like any other, and refuses a used Ready one' do
    used_ready = create(:question, :ready, usage_count: 1)
    post_delete(admin, { ids: [ready.id, used_ready.id] })
    expect(json[:data][:deleted_ids]).to eq([ready.id])
    expect(json[:data][:failed]).to contain_exactly(a_hash_including(id: used_ready.id, reason: 'in_use'))
  end

  it 'reports unknown ids without failing the rest' do
    post_delete(admin, { ids: [unused.first.id, 0] })

    expect(json[:data][:deleted_ids]).to eq([unused.first.id])
    expect(json[:data][:failed]).to contain_exactly(a_hash_including(id: 0, reason: 'not_found'))
  end

  it 'lets a teacher delete only their own unused questions in their subjects' do
    teacher = create(:user, :teacher)
    mine = create(:question, status: 'draft', created_by: teacher)
    teacher.teaching_subjects << mine.subject
    post_delete(teacher, { ids: [mine.id, unused.first.id] })

    expect(json[:data][:deleted_ids]).to eq([mine.id])
    expect(json[:data][:failed]).to contain_exactly(a_hash_including(id: unused.first.id, reason: 'forbidden'))
  end

  it 'requires ids, is audited, and is closed to students' do
    post_delete(admin, {})
    expect(response).to have_http_status(:unprocessable_content)

    post_delete(admin, { ids: [unused.first.id] })
    expect(AuditLog.where(action: 'question.bulk_deleted').count).to eq(1)

    post_delete(create(:user, :student), { ids: [unused.last.id] })
    expect(response).to have_http_status(:forbidden)
  end
end
