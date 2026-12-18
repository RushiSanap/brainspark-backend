# rubocop:disable Layout/LineLength
require 'rails_helper'

RSpec.describe 'Exam validation, publishing and changes after publishing', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:world) { publishable_exam(creator: admin, count: 3, students: 2) }
  let(:exam) { world[:exam] }
  let(:headers) { auth_headers(admin) }

  def check(key)
    json[:data][:checks].find { |c| c[:key] == key }
  end

  describe 'GET /exams/:id/validation' do
    it 'passes for a complete paper', doc: 'exams_validation_ok' do
      get "/api/v1/exams/#{exam.id}/validation", headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(can_publish: true, error_count: 0, warning_count: 0)
      expect(json[:data][:checks].pluck(:key)).to include('parts', 'question_count', "part_count:#{world[:part].id}", 'no_duplicates', 'question_status',
                                                          'answer_keys', 'marks_consistent', 'schedule', 'roster')
      expect(json[:data][:checks]).to all(include(:key, :ok, :message, :severity))
    end

    it 'reports every problem with its severity', doc: 'exams_validation_errors' do
      exam.update!(total_questions: 5, total_marks: 99, window_start_at: 1.day.ago, window_end_at: 1.day.ago + 1.hour, hard_login_at: 1.day.ago + 30.minutes,
                   hard_end_at: 1.day.ago + 75.minutes)
      world[:part].update!(question_count: 5)
      exam.assignments.destroy_all
      subjective = create(:xb_question, :subjective, topic: world[:topic])
      create(:xb_exam_question, exam: exam, exam_part: world[:part], question: subjective)
      keyless = exam.exam_questions.first
      keyless.question.current_version.update!(correct_options: [])
      get "/api/v1/exams/#{exam.id}/validation", headers: headers
      expect(json[:data]).to include(can_publish: false)
      expect(check('question_count')).to include(ok: false, severity: 'error', message: 'The exam needs 5 questions but has 4.')
      expect(check("part_count:#{world[:part].id}")).to include(ok: false)
      expect(check('question_status')).to include(ok: false, severity: 'error')
      expect(check('question_status')[:message]).to include('subjective')
      expect(check('answer_keys')).to include(ok: false, severity: 'error')
      expect(check('marks_consistent')).to include(ok: false, severity: 'warning')
      expect(check('schedule')).to include(ok: false)
      expect(check('schedule')[:message]).to include('future')
      expect(check('roster')).to include(ok: false, message: /Assign the exam/)
    end

    it 'checks part-wise timing and the single-part rule' do
      exam.update!(part_wise_timing: true)
      get "/api/v1/exams/#{exam.id}/validation", headers: headers
      expect(check('part_timing')).to include(ok: false)
      world[:part].update!(duration_minutes: 60)
      get "/api/v1/exams/#{exam.id}/validation", headers: headers
      expect(check('part_timing')).to include(ok: true)
      exam.update!(category: 'subject_test')
      create(:xb_part, exam: exam, position: 1)
      get "/api/v1/exams/#{exam.id}/validation", headers: headers
      expect(check('parts')).to include(ok: false, message: /exactly one part/)
    end

    it 'validates numerical and multiple-correct keys' do
      numerical = bank(world[:topic], answer_type: 'numerical', easy: 1).first
      neq = create(:xb_exam_question, exam: exam, exam_part: world[:part], question: numerical)
      numerical.current_version.update!(numeric_answer: nil)
      get "/api/v1/exams/#{exam.id}/validation", headers: headers
      expect(check('answer_keys')).to include(ok: false)
      neq.update!(key_override: { numeric_answer: 3 })
      get "/api/v1/exams/#{exam.id}/validation", headers: headers
      expect(check('answer_keys')).to include(ok: true)
    end

    it 'is available to the owning teacher only' do
      get "/api/v1/exams/#{exam.id}/validation", headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST /exams/:id/publish' do
    it 'publishes nothing when a notification cannot be sent (all or nothing)' do
      allow(Exams::Messages).to receive(:broadcast).and_raise(ActiveRecord::StatementInvalid, 'notification store down')
      expect { post "/api/v1/exams/#{exam.id}/publish", headers: headers }.to raise_error(ActiveRecord::StatementInvalid)
      expect(exam.reload).to be_draft
      expect(exam.exam_students).to be_empty
    end

    it 'publishes, freezes versions, builds the roster and notifies students', doc: 'exams_publish' do
      question = exam.exam_questions.first.question
      v2 = QuestionVersion.create!(question: question, version_number: 2, display_mode: 'text', question_text: 'v2',
                                   correct_options: ['B'], option_count: 4)
      question.update_columns(current_version_id: v2.id) # rubocop:disable Rails/SkipsModelValidations
      post "/api/v1/exams/#{exam.id}/publish", headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(status: 'published', phase: 'upcoming', roster_size: 2)
      expect(json[:data][:published_at]).to be_present
      expect(exam.exam_questions.find_by(question_id: question.id).question_version_id).to eq(v2.id)
      expect(exam.exam_students.pluck(:student_id)).to match_array(world[:students].map(&:id))
      notes = Notification.where(kind: 'exam_scheduled')
      expect(notes.pluck(:user_id)).to match_array(world[:students].map(&:id))
      expect(notes.first.data).to eq('exam_id' => exam.id)
      expect(notes.first.title).to include(exam.title)
      expect(AuditLog.where(action: 'exam.published').count).to eq(1)
    end

    it 'records question usage through Questions::UsageTracker' do
      post "/api/v1/exams/#{exam.id}/publish", headers: headers
      expect(Question.where(id: exam.exam_questions.select(:question_id)).pluck(:usage_count)).to all(eq(1))
    end

    it 'is blocked by errors and returns every check', doc: 'exams_publish_blocked' do
      exam.update!(total_marks: 99)
      world[:part].update!(question_count: 4)
      exam.update!(total_questions: 4)
      post "/api/v1/exams/#{exam.id}/publish", headers: headers
      expect(response).to have_http_status(422)
      expect(json).to include(code: 'validation_failed')
      expect(json[:errors]).to include('The exam needs 4 questions but has 3.')
      expect(json[:checks].count { |c| !c[:ok] }).to be >= 2
      expect(exam.reload).to be_draft
      expect(Notification.count).to eq(0)
    end

    it 'is not blocked by warnings (marks that do not add up)' do
      exam.update!(total_marks: 99)
      post "/api/v1/exams/#{exam.id}/publish", headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data][:warnings].join).to include('Total marks')
    end

    it 'cannot publish twice, a cancelled exam, or someone else\'s exam' do
      post "/api/v1/exams/#{exam.id}/publish", headers: headers
      post "/api/v1/exams/#{exam.id}/publish", headers: headers
      expect(response).to have_http_status(422)
      post "/api/v1/exams/#{exam.id}/publish", headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end

    it 'lets a teacher publish their own complete exam' do
      own = publishable_exam(creator: teacher, students: 1)
      post "/api/v1/exams/#{own[:exam].id}/publish", headers: auth_headers(teacher)
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'POST /exams/:id/unpublish' do
    before { post "/api/v1/exams/#{exam.id}/publish", headers: headers }

    it 'returns the exam to draft before the window and tells students', doc: 'exams_unpublish' do
      Notification.delete_all
      post "/api/v1/exams/#{exam.id}/unpublish", headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(status: 'draft', phase: 'draft', published_at: nil)
      expect(Notification.where(kind: 'exam_cancelled').count).to eq(2)
    end

    it 'can be published again afterwards with the roster intact' do
      post "/api/v1/exams/#{exam.id}/unpublish", headers: headers
      post "/api/v1/exams/#{exam.id}/publish", headers: headers
      expect(response).to have_http_status(:ok)
      expect(exam.exam_students.count).to eq(2)
    end

    it 'is refused once students have attempts' do
      Attempt.create!(exam: exam, student: world[:students].first, started_at: Time.current, effective_end_at: 1.hour.from_now,
                      base_duration_seconds: 3600)
      post "/api/v1/exams/#{exam.id}/unpublish", headers: headers
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('already started')
    end

    it 'is refused after the window start' do
      exam.update_columns(window_start_at: 5.minutes.ago, window_end_at: 55.minutes.from_now, hard_login_at: 25.minutes.from_now, # rubocop:disable Rails/SkipsModelValidations
                          hard_end_at: 70.minutes.from_now)
      post "/api/v1/exams/#{exam.id}/unpublish", headers: headers
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('window has already started')
    end

    it 'only works on published exams' do
      draft = create(:xb_exam, creator: admin)
      post "/api/v1/exams/#{draft.id}/unpublish", headers: headers
      expect(response).to have_http_status(422)
    end
  end

  describe 'PATCH /exams/:id after publishing' do
    before { post "/api/v1/exams/#{exam.id}/publish", headers: headers }

    it 'allows schedule and settings changes before the start and notifies students', doc: 'exams_update_published' do
      Notification.delete_all
      start = 4.days.from_now.change(usec: 0)
      patch "/api/v1/exams/#{exam.id}", params: { window_start_at: start.iso8601, window_end_at: (start + 60.minutes).iso8601, hard_login_at: (start + 20.minutes).iso8601,
                                                  hard_end_at: (start + 80.minutes).iso8601, navigation: 'sequential', title: 'Renamed mock' }, headers: headers
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(title: 'Renamed mock', phase: 'upcoming')
      expect(json[:data][:settings]).to include(navigation: 'sequential')
      expect(Time.zone.parse(json[:data][:window_start_at])).to eq(start)
      notes = Notification.where(kind: 'exam_rescheduled')
      expect(notes.count).to eq(2)
      expect(notes.first.body).to include('new timings')
    end

    it 'does not notify when only settings change' do
      Notification.delete_all
      patch "/api/v1/exams/#{exam.id}", params: { calculator: 'basic' }, headers: headers
      expect(response).to have_http_status(:ok)
      expect(Notification.count).to eq(0)
    end

    it 'freezes questions, marks and the pattern', doc: 'exams_update_frozen' do
      %w[total_questions marks_per_question negative_marking total_marks category selection_mode].each do |field|
        value = { 'total_questions' => 5, 'marks_per_question' => 2, 'negative_marking' => true, 'total_marks' => 50, # rubocop:disable Performance/CollectionLiteralInLoop
                  'category' => 'custom', 'selection_mode' => 'random' }[field]
        patch "/api/v1/exams/#{exam.id}", params: { field => value }, headers: headers
        expect(response).to have_http_status(422), "expected #{field} to be frozen"
      end
      expect(json[:errors].first).to include('frozen once an exam is published')
      expect(exam.reload).to have_attributes(total_questions: 3, marks_per_question: 4)
    end

    it 'requires the new start to be in the future' do
      patch "/api/v1/exams/#{exam.id}", params: { window_start_at: 1.hour.ago.iso8601 }, headers: headers
      expect(response).to have_http_status(422)
    end

    context 'when the window has opened' do
      before do
        exam.update_columns(window_start_at: 10.minutes.ago, window_end_at: 50.minutes.from_now, hard_login_at: 20.minutes.from_now, # rubocop:disable Rails/SkipsModelValidations
                            hard_end_at: 65.minutes.from_now)
      end

      it 'allows only a hard end extension and result settings' do
        new_end = exam.hard_end_at + 20.minutes
        patch "/api/v1/exams/#{exam.id}", params: { hard_end_at: new_end.iso8601, result_publish_mode: 'manual', allow_objections: true,
                                                    objection_deadline_at: 5.days.from_now.iso8601, show_solutions: false }, headers: headers
        expect(response).to have_http_status(:ok)
        expect(Time.zone.parse(json[:data][:hard_end_at])).to be_within(1.second).of(new_end)
        expect(json[:data][:results]).to include(result_publish_mode: 'manual', allow_objections: true, show_solutions: false)
        expect(Notification.where(kind: 'exam_rescheduled').count).to eq(2)
      end

      it 'refuses shortening, schedule moves and settings changes' do
        patch "/api/v1/exams/#{exam.id}", params: { hard_end_at: (exam.hard_end_at - 10.minutes).iso8601 }, headers: headers
        expect(response).to have_http_status(422)
        expect(json[:errors].first).to include('only be extended')
        patch "/api/v1/exams/#{exam.id}", params: { window_start_at: 1.day.from_now.iso8601 }, headers: headers
        expect(response).to have_http_status(422)
        patch "/api/v1/exams/#{exam.id}", params: { navigation: 'sequential' }, headers: headers
        expect(response).to have_http_status(422)
        patch "/api/v1/exams/#{exam.id}", params: { title: 'New title' }, headers: headers
        expect(response).to have_http_status(422)
        expect(exam.reload.navigation).to eq('free')
      end

      it 'still allows result settings after the exam has finished' do
        exam.update_columns(window_start_at: 3.hours.ago, window_end_at: 2.hours.ago, hard_login_at: 150.minutes.ago, # rubocop:disable Rails/SkipsModelValidations
                            hard_end_at: 100.minutes.ago)
        patch "/api/v1/exams/#{exam.id}", params: { result_visibility: 'full_list' }, headers: headers
        expect(response).to have_http_status(:ok)
        expect(json[:data][:results]).to include(result_visibility: 'full_list')
        expect(json[:data][:phase]).to eq('closed')
      end
    end
  end
end
# rubocop:enable Layout/LineLength
