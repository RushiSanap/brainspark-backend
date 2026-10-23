# rubocop:disable Layout/LineLength, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Exams API', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:student) { create(:student_user) }

  describe 'GET /api/v1/exams' do
    it 'lists exams with phase, counts, roster size and creator (admin sees all)', doc: 'exams_index' do
      draft = create(:xb_exam, creator: admin, title: 'Draft one')
      create(:xb_part, exam: draft)
      create(:xb_exam, :scheduled, creator: teacher, title: 'Live one', status: 'published', published_at: Time.current)
      get '/api/v1/exams', headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      titles = json[:data].pluck(:title)
      expect(titles).to contain_exactly('Draft one', 'Live one')
      row = json[:data].find { |r| r[:title] == 'Draft one' }
      expect(row).to include(phase: 'draft', status: 'draft', counts: include(parts: 1, questions: 0), roster_size: 0,
                             creator: { id: admin.id, name: admin.name })
      expect(json[:meta]).to include(page: 1, total: 2)
    end

    it 'filters by phase, status, category, target exam, q, mine and window dates' do
      target = create(:target_exam)
      upcoming = create(:xb_exam, :scheduled, creator: admin, title: 'Physics upcoming', status: 'published', target_exam: target)
      create(:xb_exam, creator: admin, title: 'Chemistry draft', category: 'chapter_test')
      create(:xb_exam, creator: admin, title: 'Old', status: 'published', window_start_at: 5.days.ago, window_end_at: 5.days.ago + 1.hour,
                       hard_login_at: 5.days.ago + 30.minutes, hard_end_at: 5.days.ago + 75.minutes)
      create(:xb_exam, creator: teacher, title: 'By teacher', status: 'cancelled')
      h = auth_headers(admin)

      get '/api/v1/exams', params: { phase: 'upcoming' }, headers: h
      expect(json[:data].pluck(:id)).to eq([upcoming.id])
      get '/api/v1/exams', params: { phase: 'closed' }, headers: h
      expect(json[:data].pluck(:title)).to eq(['Old'])
      get '/api/v1/exams', params: { phase: 'cancelled' }, headers: h
      expect(json[:data].pluck(:title)).to eq(['By teacher'])
      get '/api/v1/exams', params: { status: 'draft', category: 'chapter_test' }, headers: h
      expect(json[:data].pluck(:title)).to eq(['Chemistry draft'])
      get '/api/v1/exams', params: { target_exam_id: target.id }, headers: h
      expect(json[:data].pluck(:id)).to eq([upcoming.id])
      get '/api/v1/exams', params: { q: 'physics' }, headers: h
      expect(json[:data].pluck(:id)).to eq([upcoming.id])
      get '/api/v1/exams', params: { mine: 'true' }, headers: h
      expect(json[:data].size).to eq(3)
      get '/api/v1/exams', params: { from: 1.day.from_now.to_date.to_s, to: 3.days.from_now.to_date.to_s }, headers: h
      expect(json[:data].pluck(:id)).to eq([upcoming.id])
    end

    it 'paginates and sorts' do
      create_list(:xb_exam, 3, creator: admin)
      get '/api/v1/exams', params: { per_page: 2, page: 2, sort: 'title', dir: 'asc' }, headers: auth_headers(admin)
      expect(json[:data].size).to eq(1)
      expect(json[:meta]).to include(page: 2, per_page: 2, total: 3, pages: 2)
    end

    it 'shows a teacher only their own exams' do
      mine = create(:xb_exam, creator: teacher)
      create(:xb_exam, creator: admin)
      get '/api/v1/exams', headers: auth_headers(teacher)
      expect(json[:data].pluck(:id)).to eq([mine.id])
    end

    it 'forbids students and requires a token' do
      get '/api/v1/exams', headers: auth_headers(student)
      expect(response).to have_http_status(:forbidden)
      get '/api/v1/exams'
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /api/v1/exams/:id' do
    it 'returns the full detail with parts, settings, schedule, assignments and validation', doc: 'exams_show' do
      world = publishable_exam(creator: admin)
      get "/api/v1/exams/#{world[:exam].id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data).to include(id: world[:exam].id, phase: 'draft', description: nil)
      expect(data[:pattern]).to include(total_questions: 3, total_marks: 12.0, marks_per_question: 4.0)
      expect(data[:settings]).to include(navigation: 'free', timer_mode: 'continuous')
      expect(data[:schedule]).to include(:window_start_at, :hard_login_at, :hard_end_at, duration_minutes: 60)
      expect(data[:parts].first).to include(id: world[:part].id, question_count: 3, selected_count: 3)
      expect(data[:assignments]).to include(batch_ids: [world[:batch].id], grade_ids: [], student_ids: [])
      expect(data[:validation]).to include(can_publish: true, error_count: 0)
      expect(data[:editable]).to include(pattern: true, questions: true)
    end

    it 'is 404 for an unknown exam and 403 for another teacher' do
      get '/api/v1/exams/0', headers: auth_headers(admin)
      expect(response).to have_http_status(:not_found)
      other = create(:xb_exam, creator: admin)
      get "/api/v1/exams/#{other.id}", headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST /api/v1/exams' do
    it 'creates a draft and recalculates total marks from questions x marks', doc: 'exams_create' do
      target = create(:target_exam)
      post '/api/v1/exams', params: { title: 'Weekly test', category: 'full_mock', target_exam_id: target.id, total_questions: 30, marks_per_question: 4,
                                      duration_minutes: 90, negative_marking: true, negative_marks: 1 }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      data = json[:data]
      expect(data).to include(title: 'Weekly test', status: 'draft', total_marks: 120.0)
      expect(data[:creator][:id]).to eq(admin.id)
      expect(AuditLog.where(action: 'exam.created').count).to eq(1)
    end

    it 'derives marks per question from total marks / total questions' do
      post '/api/v1/exams', params: { title: 'T', total_questions: 90, total_marks: 360 }, headers: auth_headers(admin)
      expect(json[:data]).to include(marks_per_question: 4.0, total_marks: 360.0)
    end

    it 'keeps both numbers when they disagree and reports a warning' do
      post '/api/v1/exams', params: { title: 'T', total_questions: 10, total_marks: 50, marks_per_question: 4 },
                            headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      expect(json[:data]).to include(total_marks: 50.0, marks_per_question: 4.0)
      expect(json[:data][:warnings].join).to match(/Total marks \(50.0\) differ from questions x marks \(40.0\)/)
    end

    it 'creates a single part for a single-subject exam' do
      subject_record = create(:subject, name: 'Physics')
      post '/api/v1/exams',
           params: { title: 'Physics test', category: 'subject_test', subject_id: subject_record.id, total_questions: 20 }, headers: auth_headers(admin)
      expect(json[:data][:parts].map { |p| p.slice(:name, :question_count) }).to eq([{ name: 'Physics', question_count: 20 }])
    end

    it 'creates an exam from the built-in NEET template' do
      %w[Physics Chemistry Biology].each { |n| create(:subject, name: n) }
      create(:target_exam, name: 'NEET')
      post '/api/v1/exams', params: { title: 'NEET mock 1', template_id: 'builtin:neet' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      data = json[:data]
      expect(data[:pattern]).to include(total_questions: 180, total_marks: 720.0, marks_per_question: 4.0, negative_marking: true,
                                        negative_marks: 1.0)
      expect(data[:duration_minutes]).to eq(200)
      expect(data[:parts].map do |p|
        [p[:name], p[:question_count],
         p[:subject]&.dig(:name)]
      end).to eq([['Physics', 45, 'Physics'], ['Chemistry', 45, 'Chemistry'], ['Biology', 90, 'Biology']])
      expect(data[:target_exam][:name]).to eq('NEET')
    end

    it 'creates the MHT-CET template with Mathematics at +2' do
      post '/api/v1/exams', params: { title: 'CET', template_id: 'builtin:mht_cet_pcm' }, headers: auth_headers(admin)
      expect(json[:data][:pattern]).to include(total_questions: 150, total_marks: 200.0, negative_marking: false)
      maths = json[:data][:parts].find { |p| p[:name] == 'Mathematics' }
      expect(maths).to include(question_count: 50, marks_per_question: 2.0)
      expect(json[:data][:warnings]).to be_empty
    end

    it 'validates input' do
      post '/api/v1/exams', params: { title: '' }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      post '/api/v1/exams', params: { title: 'X', category: 'nonsense' }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      post '/api/v1/exams', params: { title: 'X', window_start_at: 'not a date' }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('not a valid date')
      post '/api/v1/exams', params: { title: 'X', target_exam_id: 0 }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end

    it 'lets teachers create exams but only for their subjects; students are refused' do
      physics = create(:subject)
      chemistry = create(:subject)
      teacher.teacher_subjects.create!(subject: physics)
      post '/api/v1/exams', params: { title: 'Mine', parts: [{ name: 'Physics', subject_id: physics.id, question_count: 5 }] },
                            headers: auth_headers(teacher)
      expect(response).to have_http_status(:created)
      expect(json[:data][:creator][:id]).to eq(teacher.id)
      post '/api/v1/exams', params: { title: 'Nope', parts: [{ name: 'Chem', subject_id: chemistry.id, question_count: 5 }] },
                            headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      expect(Exam.where(title: 'Nope')).to be_empty
      post '/api/v1/exams', params: { title: 'S' }, headers: auth_headers(student)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'PATCH /api/v1/exams/:id' do
    let(:exam) { create(:xb_exam, creator: admin, total_questions: 10, marks_per_question: 4, total_marks: 40) }

    it 'recalculates total marks when questions or marks per question change' do
      patch "/api/v1/exams/#{exam.id}", params: { marks_per_question: 3 }, headers: auth_headers(admin)
      expect(json[:data]).to include(total_marks: 30.0)
      patch "/api/v1/exams/#{exam.id}", params: { total_questions: 20 }, headers: auth_headers(admin)
      expect(json[:data]).to include(total_marks: 60.0)
      patch "/api/v1/exams/#{exam.id}", params: { total_marks: 100 }, headers: auth_headers(admin)
      expect(json[:data]).to include(marks_per_question: 5.0, total_marks: 100.0)
      expect(AuditLog.where(action: 'exam.updated').count).to eq(3)
    end

    it 'updates details, settings and schedule (filling in the missing hard times)', doc: 'exams_update' do
      start = 3.days.from_now.change(usec: 0)
      patch "/api/v1/exams/#{exam.id}", params: { title: 'Renamed', navigation: 'sequential', allow_back: false, early_submit: 'after_minutes', early_submit_after_minutes: 30,
                                                  timer_mode: 'pause', calculator: 'scientific', window_start_at: start.iso8601, duration_minutes: 90 }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      data = json[:data]
      expect(data).to include(title: 'Renamed')
      expect(data[:settings]).to include(navigation: 'sequential', allow_back: false, early_submit: 'after_minutes', timer_mode: 'pause',
                                         calculator: 'scientific')
      expect(Time.zone.parse(data[:schedule][:window_end_at])).to eq(start + 90.minutes)
      expect(Time.zone.parse(data[:schedule][:hard_end_at])).to eq(start + 105.minutes)
      expect(Time.zone.parse(data[:schedule][:hard_login_at])).to eq(start + 30.minutes)
    end

    it 'rejects inconsistent schedules and bad enum values' do
      start = 3.days.from_now.change(usec: 0)
      patch "/api/v1/exams/#{exam.id}",
            params: { window_start_at: start.iso8601, hard_login_at: (start - 5.minutes).iso8601, hard_end_at: (start + 90.minutes).iso8601 }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      expect(json[:errors].join).to include('after the window start')
      patch "/api/v1/exams/#{exam.id}", params: { navigation: 'sideways' }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end

    it 're-applies marks to existing questions that were not edited by hand' do
      part = create(:xb_part, exam: exam)
      free = create(:xb_exam_question, exam: exam, exam_part: part, marks: 4)
      edited = create(:xb_exam_question, exam: exam, exam_part: part, marks: 9, marks_overridden: true)
      patch "/api/v1/exams/#{exam.id}", params: { marks_per_question: 2, negative_marking: true, negative_marks: 0.5 },
                                        headers: auth_headers(admin)
      expect(free.reload).to have_attributes(marks: 2, negative_marks: 0.5)
      expect(edited.reload.marks).to eq(9)
    end

    it 'does not let a teacher edit someone else\'s exam' do
      patch "/api/v1/exams/#{exam.id}", params: { title: 'Hijack' }, headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
    end

    it 'refuses to change a cancelled exam' do
      exam.update!(status: 'cancelled')
      patch "/api/v1/exams/#{exam.id}", params: { title: 'x' }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end
  end

  describe 'DELETE /api/v1/exams/:id' do
    it 'deletes a draft with its parts and questions' do
      world = publishable_exam(creator: admin)
      delete "/api/v1/exams/#{world[:exam].id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:no_content)
      expect(Exam.exists?(world[:exam].id)).to be(false)
      expect(ExamQuestion.count).to eq(0)
      expect(AuditLog.where(action: 'exam.deleted').count).to eq(1)
    end

    it 'refuses published exams' do
      exam = create(:xb_exam, :scheduled, creator: admin, status: 'published')
      delete "/api/v1/exams/#{exam.id}", headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      expect(Exam.exists?(exam.id)).to be(true)
    end

    it 'allows a teacher to delete only their own' do
      own = create(:xb_exam, creator: teacher)
      other = create(:xb_exam, creator: admin)
      delete "/api/v1/exams/#{other.id}", headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      delete "/api/v1/exams/#{own.id}", headers: auth_headers(teacher)
      expect(response).to have_http_status(:no_content)
    end
  end

  describe 'PUT /api/v1/exams/:id/parts' do
    let(:exam) { create(:xb_exam, creator: admin, marks_per_question: 4) }
    let(:physics) { create(:subject, name: 'Physics') }
    let(:chemistry) { create(:subject, name: 'Chemistry') }

    it 'replaces the part list and sets the exam totals', doc: 'exams_parts' do
      put "/api/v1/exams/#{exam.id}/parts", params: { parts: [{ name: 'Physics', subject_id: physics.id, question_count: 45, position: 0 },
                                                              { name: 'Chemistry', subject_id: chemistry.id, question_count: 45,
                                                                position: 1, duration_minutes: 60 }] },
                                            headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data][:parts].map { |p| [p[:name], p[:question_count]] }).to eq([['Physics', 45], ['Chemistry', 45]])
      expect(json[:data][:pattern]).to include(total_questions: 90, total_marks: 360.0)
    end

    it 'keeps a part (and its questions) when it is sent again without an id' do
      put "/api/v1/exams/#{exam.id}/parts", params: { parts: [{ name: 'Physics', subject_id: physics.id, question_count: 5 }] },
                                            headers: auth_headers(admin)
      part = exam.parts.sole
      create(:xb_exam_question, exam: exam, exam_part: part)
      put "/api/v1/exams/#{exam.id}/parts", params: { parts: [{ name: 'physics', subject_id: physics.id, question_count: 8 },
                                                              { name: 'Chemistry', subject_id: chemistry.id,
                                                                question_count: 4 }] }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(part.reload).to have_attributes(question_count: 8, name: 'physics')
      expect(part.exam_questions.count).to eq(1)
    end

    it 'refuses to drop a part that still has questions' do
      put "/api/v1/exams/#{exam.id}/parts", params: { parts: [{ name: 'A', question_count: 5 }, { name: 'B', question_count: 5 }] },
                                            headers: auth_headers(admin)
      create(:xb_exam_question, exam: exam, exam_part: exam.parts.first)
      put "/api/v1/exams/#{exam.id}/parts", params: { parts: [{ name: 'B', question_count: 5 }] }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      expect(json[:errors].first).to include('still has questions')
      expect(exam.parts.count).to eq(2)
    end

    it 'enforces exactly one part for single-subject exams and valid input' do
      exam.update!(category: 'subject_test')
      put "/api/v1/exams/#{exam.id}/parts", params: { parts: [{ name: 'A', question_count: 5 }, { name: 'B', question_count: 5 }] },
                                            headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      put "/api/v1/exams/#{exam.id}/parts", params: { parts: [{ name: '', question_count: 5 }] }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
      put "/api/v1/exams/#{exam.id}/parts", params: { parts: [{ name: 'A', subject_id: 0, question_count: 5 }] },
                                            headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end

    it 'restricts teachers to their subjects' do
      own = create(:xb_exam, creator: teacher)
      teacher.teacher_subjects.create!(subject: physics)
      put "/api/v1/exams/#{own.id}/parts", params: { parts: [{ name: 'Chem', subject_id: chemistry.id, question_count: 5 }] },
                                           headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)
      put "/api/v1/exams/#{own.id}/parts", params: { parts: [{ name: 'Phy', subject_id: physics.id, question_count: 5 }] },
                                           headers: auth_headers(teacher)
      expect(response).to have_http_status(:ok)
    end

    it 'is frozen after publishing' do
      published = create(:xb_exam, :scheduled, creator: admin, status: 'published')
      put "/api/v1/exams/#{published.id}/parts", params: { parts: [{ name: 'A', question_count: 5 }] }, headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end
  end

  describe 'POST /api/v1/exams/:id/clone' do
    it 'copies settings, parts, questions and rules into a new draft without schedule or assignments' do
      world = publishable_exam(creator: admin)
      world[:exam].selection_rules.create!(exam_part: world[:part], config: { 'part_id' => world[:part].id, 'count' => 3 })
      world[:exam].exam_questions.first.update!(locked: true)
      post "/api/v1/exams/#{world[:exam].id}/clone", headers: auth_headers(teacher)
      expect(response).to have_http_status(:forbidden)

      post "/api/v1/exams/#{world[:exam].id}/clone", params: { title: 'Second try' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      copy = Exam.find(json[:data][:id])
      expect(copy).to have_attributes(title: 'Second try', status: 'draft', window_start_at: nil, creator_id: admin.id)
      expect(copy.id).not_to eq(world[:exam].id)
      expect(copy.parts.size).to eq(1)
      expect(copy.exam_questions.pluck(:question_id)).to match_array(world[:exam].exam_questions.pluck(:question_id))
      expect(copy.exam_questions.where(locked: true).count).to eq(1)
      expect(copy.selection_rules.first.config['part_id']).to eq(copy.parts.first.id)
      expect(copy.assignments).to be_empty
      expect(world[:exam].reload.exam_questions.count).to eq(3)
    end

    it 'lets a teacher clone their own exam' do
      own = create(:xb_exam, creator: teacher, title: 'Own')
      post "/api/v1/exams/#{own.id}/clone", headers: auth_headers(teacher)
      expect(response).to have_http_status(:created)
      expect(json[:data][:title]).to eq('Copy of Own')
    end
  end

  describe 'POST /api/v1/exams/:id/cancel' do
    it 'cancels a published exam and notifies its roster', doc: 'exams_cancel' do
      world = publishable_exam(creator: admin)
      post "/api/v1/exams/#{world[:exam].id}/publish", headers: auth_headers(admin)
      Notification.delete_all
      post "/api/v1/exams/#{world[:exam].id}/cancel", params: { reason: 'Power cut at the centre.' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(json[:data]).to include(status: 'cancelled', phase: 'cancelled')
      expect(Notification.where(kind: 'exam_cancelled').count).to eq(2)
      expect(Notification.where(kind: 'exam_cancelled').first.body).to include('Power cut')
    end

    it 'cannot cancel twice' do
      exam = create(:xb_exam, creator: admin, status: 'cancelled')
      post "/api/v1/exams/#{exam.id}/cancel", headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end

    it 'cancels a draft without notifications and refuses finished exams' do
      draft = create(:xb_exam, creator: admin)
      post "/api/v1/exams/#{draft.id}/cancel", headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)
      expect(Notification.count).to eq(0)
      closed = create(:xb_exam, creator: admin, status: 'published', window_start_at: 3.days.ago, window_end_at: 3.days.ago + 1.hour,
                                hard_login_at: 3.days.ago + 30.minutes, hard_end_at: 3.days.ago + 75.minutes)
      post "/api/v1/exams/#{closed.id}/cancel", headers: auth_headers(admin)
      expect(response).to have_http_status(422)
    end
  end
end
# rubocop:enable Layout/LineLength, RSpec/MultipleMemoizedHelpers
