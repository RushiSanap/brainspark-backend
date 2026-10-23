require 'rails_helper'

# End to end with the real evaluation engine (nothing stubbed): resolving an objection re-marks every attempt and the
# analytics endpoints immediately show the new scores, ranks and question statistics.
RSpec.describe 'Objection resolution with the real evaluation engine', type: :request do
  let!(:world) { AnalyticsWorld.tiny }
  let(:exam) { world.exam }
  let(:headers) { auth_headers(world.admin) }
  let(:q3) { world.eq(3) }

  # Q3 (key C): S1 and S2 chose C; S3 and S9 chose A; S5 D; S7 and S10 B; S4, S6, S8 skipped it.
  before do
    exam.update!(negative_marking: true, numerical_negative: true, allow_objections: true)
    Evaluation::ReevaluateExam.call(exam: exam)
  end

  def scores = world.results.transform_values { |r| r.reload.score.to_f }

  it 'the seeded results agree with what the engine computes' do
    expect(scores).to eq(1 => 15.0, 2 => 15.0, 3 => 7.0, 4 => 7.0, 5 => 10.0, 6 => 7.0, 7 => 6.0, 8 => 2.0, 9 => 2.0, 10 => 6.0)
  end

  it 'change_key re-marks every attempt and updates ranks, rank list and question statistics' do
    objection = create(:an_objection, exam_question: q3, student: world.student(3))
    body = { resolution: 'change_key', correct_options: ['A'], note: 'A is right' }
    post "/api/v1/objections/#{objection.id}/resolve", params: body, headers: headers
    expect(response).to have_http_status(:ok)
    expect(scores).to include(3 => 12.0, 9 => 7.0, 1 => 10.0, 2 => 10.0, 5 => 10.0, 4 => 7.0)

    get "/api/v1/exams/#{exam.id}/analytics/rank_list?top=1", headers: headers
    expect(json[:data].first).to include(score: 12.0, rank_overall: 1)
    expect(json[:data].first[:student][:name]).to eq('Student 3')

    get "/api/v1/exams/#{exam.id}/analytics/breakdown?level=question", headers: headers
    item = json[:data][:items][2]
    expect(item).to include(correct: 2, wrong: 5, skipped: 3, difficulty_index: 0.2)
    expect(item[:key]).to include(correct_options: ['A'], original_correct_options: ['C'])
    expect(item[:option_distribution].find { |o| o[:label] == 'A' }).to include(count: 2, correct: true)
    expect(Notification.where(kind: 'answer_key_changed', user: world.student(1)).count).to eq(1)
  end

  it 'accept_multiple keeps C correct and also accepts A' do
    objection = create(:an_objection, exam_question: q3, student: world.student(3))
    post "/api/v1/objections/#{objection.id}/resolve", params: { resolution: 'accept_multiple', correct_options: ['A'] }, headers: headers
    expect(scores).to include(1 => 15.0, 2 => 15.0, 3 => 12.0, 9 => 7.0)
    get "/api/v1/exams/#{exam.id}/analytics/breakdown?level=question", headers: headers
    expect(json[:data][:items][2]).to include(correct: 4, wrong: 3)
  end

  it 'drop (excluded) removes the question from every score and from max_score' do
    post "/api/v1/exams/#{exam.id}/questions/#{q3.id}/key", params: { resolution: 'drop', dropped_mode: 'excluded' }, headers: headers
    expect(response).to have_http_status(:ok)
    expect(scores).to include(1 => 11.0, 3 => 8.0, 8 => 2.0)
    expect(Result.where(exam: exam).pluck(:max_score).uniq).to eq([16.0])
    get "/api/v1/exams/#{exam.id}/analytics/breakdown?level=question", headers: headers
    expect(json[:data][:items][2]).to include(dropped: 10, attempted: 0)
    get "/api/v1/exams/#{exam.id}/analytics/summary", headers: headers
    expect(json[:data][:scores]).to include(max_score: 16.0, highest: 11.0)
  end

  it 'reject leaves every score alone' do
    objection = create(:an_objection, exam_question: q3, student: world.student(3))
    post "/api/v1/objections/#{objection.id}/resolve", params: { resolution: 'reject', note: 'Key stands' }, headers: headers
    expect(scores).to include(1 => 15.0, 3 => 7.0)
    expect(objection.reload.status).to eq('rejected')
  end
end
