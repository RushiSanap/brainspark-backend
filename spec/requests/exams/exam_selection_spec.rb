# rubocop:disable Layout/LineLength, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Exam selection API', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:world) { build_taxonomy(chapters: 3, topics_per_chapter: 1) }
  let(:chapters) { world[:chapters] }
  let(:topics) { chapters.map { |c| world[:topics][c].first } }
  let(:exam) { create(:xb_exam, creator: admin, total_questions: 45, marks_per_question: 4, total_marks: 180) }
  let!(:part) { create(:xb_part, exam: exam, subject: world[:subject], question_count: 45, position: 0) }
  let(:base) { "/api/v1/exams/#{exam.id}/selection" }
  let(:headers) { auth_headers(admin) }
  let(:selection) do
    { part_id: part.id, count: 45, scope: { level: 'subject', ids: [world[:subject].id] },
      distribution: { level: 'chapter', mode: 'percent', items: chapters.zip([40, 35, 25]).map { |c, v| { id: c.id, value: v } } },
      difficulty_mix: { mode: 'percent', easy: 30, medium: 50, hard: 20 }, fallback: 'none' }
  end

  before { topics.each { |t| bank(t, easy: 20, medium: 25, hard: 15) } }

  describe 'POST /selection/pool_preview' do
    it 'returns needed vs available per rule cell and writes nothing', doc: 'exams_selection_pool_preview' do
      post "#{base}/pool_preview", params: { selections: [selection] }, headers: headers, as: :json
      expect(response).to have_http_status(:ok)
      part_data = json[:data][:parts].first
      expect(part_data).to include(part_id: part.id, count: 45, to_generate: 45, feasible: true, pool_size: 180)
      expect(part_data[:cells].size).to eq(9)
      expect(part_data[:cells].sum { |c| c[:needed] }).to eq(45)
      chapter_totals = part_data[:cells].group_by { |c| c[:id] }.transform_values { |l| l.sum { |c| c[:needed] } }
      expect(chapter_totals.values).to eq([18, 16, 11])
      hard = part_data[:cells].find { |c| c[:difficulty] == 'hard' }
      expect(hard).to include(available: 15, shortfall: 0)
      expect(hard[:label]).to match(%r{Chapter \d+ / Hard})
      expect(ExamQuestion.count).to eq(0)
      expect(SelectionRule.count).to eq(0)
    end

    it 'reports shortages ("need 3, available 2")' do
      Question.where(topic: topics[0], difficulty: 'hard').offset(2).destroy_all
      sel = selection.merge(count: 3, distribution: { mode: 'none' }, scope: { level: 'topic', ids: [topics[0].id] },
                            difficulty_mix: { mode: 'count', hard: 3 })
      post "#{base}/pool_preview", params: { selection: sel }, headers: headers, as: :json
      part_data = json[:data][:parts].first
      expect(part_data[:feasible]).to be(false)
      expect(part_data[:shortages].first).to include(needed: 3, available: 2, missing: 1)
    end

    it 'validates the selection JSON' do
      bad = selection.merge(distribution: { level: 'chapter', mode: 'percent',
                                            items: [{ id: chapters[0].id, value: 70 }, { id: chapters[1].id, value: 50 }] })
      post "#{base}/pool_preview", params: { selections: [bad] }, headers: headers, as: :json
      expect(response).to have_http_status(422)
      expect(json[:errors].join).to include('more than 100')
      post "#{base}/pool_preview", params: { selections: [selection.merge(scope: { level: 'galaxy', ids: [] })] }, headers: headers,
                                   as: :json
      expect(response).to have_http_status(422)
      post "#{base}/pool_preview", params: {}, headers: headers, as: :json
      expect(response).to have_http_status(422)
      post "#{base}/pool_preview", params: { selections: [selection.merge(part_id: 0)] }, headers: headers, as: :json
      expect(response).to have_http_status(404)
    end
  end

  describe 'POST /selection/generate' do
    it 'generates the paper honouring distribution and difficulty mix', doc: 'exams_selection_generate' do
      post "#{base}/generate", params: { selections: [selection] }, headers: headers, as: :json
      expect(response).to have_http_status(:created)
      result = json[:data][:parts].first
      expect(result).to include(part_id: part.id, requested: 45, existing_kept: 0, generated: 45, replaced_unlocked: 0, shortages: [])
      expect(result[:questions].first).to include(:exam_question_id, :question_id, :position, :rule_key)
      expect(exam.exam_questions.count).to eq(45)
      by_chapter = exam.exam_questions.includes(:question).group_by { |eq| eq.question.chapter_id }.transform_values(&:size)
      expect(by_chapter.values).to eq([18, 16, 11])
      diffs = exam.exam_questions.includes(:question).group_by { |eq| eq.question.difficulty }.transform_values(&:size)
      expect(diffs).to eq('easy' => 14, 'medium' => 22, 'hard' => 9)
      expect(exam.exam_questions.pluck(:source).uniq).to eq(['random'])
      expect(exam.exam_questions.pick(:rule_key)).to match(/\Achapter:\d+\|(easy|medium|hard)\z/)
      expect(exam.selection_rules.sole.config).to include('count' => 45, 'fallback' => 'none')
      expect(AuditLog.where(action: 'exam.questions_generated').count).to eq(1)
    end

    it 'returns shortages and writes nothing when the pool is too small', doc: 'exams_selection_insufficient' do
      sel = selection.merge(count: 500, distribution: { mode: 'none' })
      post "#{base}/generate", params: { selections: [sel] }, headers: headers, as: :json
      expect(response).to have_http_status(422)
      expect(json[:code]).to eq('insufficient_pool')
      expect(json[:shortages].first).to include(:key, :label, :needed, :available, :missing)
      expect(exam.exam_questions.count).to eq(0)
    end

    it 'keeps manual questions and generates only the gap (hybrid)' do
      Question.where(topic: topics[0]).limit(10).each do |q|
        create(:xb_exam_question, exam: exam, exam_part: part, question: q, source: 'manual')
      end
      post "#{base}/generate", params: { selections: [selection.merge(distribution_basis: 'whole_exam', difficulty_mix: nil)] },
                               headers: headers, as: :json
      expect(response).to have_http_status(:created)
      expect(json[:data][:parts].first).to include(existing_kept: 10, generated: 35)
      by_chapter = exam.exam_questions.includes(:question).group_by { |eq| eq.question.chapter_id }.transform_values(&:size)
      expect(by_chapter.values).to eq([18, 16, 11])
      expect(exam.reload.selection_mode).to eq('hybrid')
    end

    it 'can keep earlier random picks with keep_existing_random' do
      post "#{base}/generate", params: { selections: [selection.merge(count: 10, distribution: { mode: 'none' }, difficulty_mix: nil)] },
                               headers: headers, as: :json
      first_ids = exam.exam_questions.pluck(:question_id)
      post "#{base}/generate",
           params: { keep_existing_random: true, selections: [selection.merge(count: 15, distribution: { mode: 'none' }, difficulty_mix: nil)] }, headers: headers, as: :json
      expect(exam.exam_questions.count).to eq(15)
      expect(exam.exam_questions.pluck(:question_id) & first_ids).to match_array(first_ids)
    end

    it 'is frozen after publishing, and teacher rules apply' do
      other_teacher_exam = create(:xb_exam, creator: teacher)
      teacher_part = create(:xb_part, exam: other_teacher_exam, subject: world[:subject], question_count: 5)
      sel = { part_id: teacher_part.id, count: 5, scope: { level: 'subject', ids: [world[:subject].id] } }
      post "/api/v1/exams/#{other_teacher_exam.id}/selection/generate", params: { selections: [sel] }, headers: auth_headers(teacher),
                                                                        as: :json
      expect(response).to have_http_status(:forbidden)
      teacher.teacher_subjects.create!(subject: world[:subject])
      post "/api/v1/exams/#{other_teacher_exam.id}/selection/generate", params: { selections: [sel] }, headers: auth_headers(teacher),
                                                                        as: :json
      expect(response).to have_http_status(:created)
      post "#{base}/generate", params: { selections: [selection] }, headers: auth_headers(teacher), as: :json
      expect(response).to have_http_status(:forbidden)
      exam.update_columns(status: 'published') # rubocop:disable Rails/SkipsModelValidations
      post "#{base}/generate", params: { selections: [selection] }, headers: headers, as: :json
      expect(response).to have_http_status(422)
    end
  end

  describe 'POST /selection/regenerate' do
    it 'keeps locked questions and re-picks the rest with the stored rules', doc: 'exams_selection_regenerate' do
      post "#{base}/generate", params: { selections: [selection] }, headers: headers, as: :json
      locked = exam.exam_questions.order(:position).first(10)
      locked.each { |eq| eq.update!(locked: true) }
      old = exam.exam_questions.where(locked: false).pluck(:question_id)
      post "#{base}/regenerate", headers: headers, as: :json
      expect(response).to have_http_status(:ok)
      expect(json[:data][:parts].first).to include(regenerated: 35, unchanged: 0, kept_locked: 10, kept_manual: 0)
      expect(exam.exam_questions.count).to eq(45)
      expect(exam.exam_questions.where(locked: true).pluck(:id)).to match_array(locked.map(&:id))
      expect(exam.exam_questions.where(locked: false).pluck(:question_id) & old).to be_empty
      expect(exam.exam_questions.includes(:question).group_by do |eq|
        eq.question.chapter_id
      end.transform_values(&:size).values).to eq([18, 16, 11])
    end

    it 'needs stored rules' do
      post "#{base}/regenerate", headers: headers, as: :json
      expect(response).to have_http_status(422)
    end
  end

  describe 'GET /selection/summary' do
    it 'compares counts with the rules per part, section, chapter, topic and difficulty', doc: 'exams_selection_summary' do
      post "#{base}/generate", params: { selections: [selection] }, headers: headers, as: :json
      get "#{base}/summary", headers: headers
      expect(response).to have_http_status(:ok)
      summary = json[:data][:parts].first
      expect(summary).to include(part_id: part.id, target_count: 45, selected_count: 45, random_count: 45, manual_count: 0)
      expect(summary[:by_chapter].map { |r| [r[:selected], r[:target]] }.sort).to eq([[11, 11], [16, 16], [18, 18]])
      expect(summary[:by_difficulty].map do |r|
        [r[:difficulty], r[:selected], r[:target]]
      end).to eq([['easy', 14, 14], %w[medium 22 22].then do |d, a, b|
        [d, a.to_i, b.to_i]
      end, ['hard', 9, 9]])
      expect(summary[:by_section].first).to include(selected: 45, target: 45)
      expect(summary[:cells].pluck(:status).uniq).to eq(['ok'])
      expect(json[:data]).to include(selected_total: 45, target_total: 45)
    end

    it 'works for a hand-made paper without rules' do
      create(:xb_exam_question, exam: exam, exam_part: part, question: Question.first)
      get "#{base}/summary", headers: headers
      summary = json[:data][:parts].first
      expect(summary).to include(selected_count: 1, manual_count: 1, rule: nil)
      expect(summary[:by_difficulty].pluck(:target)).to all(be_nil)
    end
  end
end
# rubocop:enable Layout/LineLength, RSpec/MultipleMemoizedHelpers
