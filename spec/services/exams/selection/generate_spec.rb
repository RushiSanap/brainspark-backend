# rubocop:disable Layout/LineLength, RSpec/MultipleMemoizedHelpers
require 'rails_helper'

RSpec.describe 'Exams selection engine' do # rubocop:disable RSpec/DescribeClass
  let(:admin) { create(:user, :admin) }
  let(:world) { build_taxonomy(chapters: 3, topics_per_chapter: 1) }
  let(:subject_record) { world[:subject] }
  let(:chapters) { world[:chapters] }
  let(:topics) { chapters.map { |c| world[:topics][c].first } }
  let(:exam) { create(:xb_exam, creator: admin, total_questions: 90, marks_per_question: 4, total_marks: 360) }
  let!(:part) { create(:xb_part, exam: exam, subject: subject_record, question_count: 90, position: 0) }
  let(:rng) { Random.new(7) }

  def selection(overrides = {})
    { part_id: part.id, count: 90, scope: { level: 'subject', ids: [subject_record.id] } }.merge(overrides)
  end

  def fill_bank(per_chapter: { easy: 15, medium: 15, hard: 10 })
    topics.each { |t| bank(t, **per_chapter) }
  end

  def generate(selections, **)
    Exams::Selection::Generate.call(exam: exam, user: admin, selections: [selections].flatten(1), rng: rng, **)
  end

  describe 'pool preview' do
    it 'reports needed vs available for every rule cell without picking anything' do
      bank(topics[0], easy: 5, medium: 5, hard: 2)
      bank(topics[1], easy: 5)
      parts = Exams::Selection::PoolPreview.call(
        exam: exam, user: admin,
        selections: [selection(count: 12, fallback: 'accept_fewer', distribution: { level: 'chapter', mode: 'count', items: [{ id: chapters[0].id, value: 6 }, { id: chapters[1].id, value: 6 }] },
                               difficulty_mix: { mode: 'count', easy: 6, medium: 4, hard: 2 })]
      )
      cells = parts.first[:cells].index_by { |c| c[:key] }
      expect(cells["chapter:#{chapters[0].id}|hard"]).to include(needed: 1, available: 2, shortfall: 0)
      expect(cells["chapter:#{chapters[1].id}|hard"]).to include(needed: 1, available: 0, shortfall: 1)
      expect(cells["chapter:#{chapters[1].id}|medium"]).to include(needed: 2, available: 0)
      expect(parts.first).to include(to_generate: 12, feasible: false, pool_size: 17)
      expect(parts.first[:shortages].pluck(:label)).to include(a_string_matching(/Hard/))
      expect(ExamQuestion.count).to eq(0)
    end

    it 'excludes questions already in the exam from the available count' do
      qs = bank(topics[0], easy: 10)
      create(:xb_exam_question, exam: exam, exam_part: part, question: qs.first)
      parts = Exams::Selection::PoolPreview.call(exam: exam, user: admin, selections: [selection(count: 5)])
      expect(parts.first[:pool_size]).to eq(9)
      expect(parts.first[:existing_in_part]).to eq(1)
      expect(parts.first[:to_generate]).to eq(4)
    end
  end

  describe 'generate' do
    before { fill_bank }

    it 'picks the exact counts per chapter (40/35/25 of 45 -> 18/16/11) and tags source and rule_key' do
      exam.update!(total_questions: 45)
      part.update!(question_count: 45)
      results = generate(selection(count: 45, distribution: { level: 'chapter', mode: 'percent',
                                                              items: chapters.zip([40, 35, 25]).map { |c, v| { id: c.id, value: v } } }))
      expect(results.first.created.size).to eq(45)
      by_chapter = exam.exam_questions.includes(:question).group_by { |eq| eq.question.chapter_id }.transform_values(&:size)
      expect(by_chapter).to eq(chapters[0].id => 18, chapters[1].id => 16, chapters[2].id => 11)
      expect(exam.exam_questions.pluck(:source).uniq).to eq(['random'])
      expect(exam.exam_questions.pluck(:rule_key).uniq).to contain_exactly("chapter:#{chapters[0].id}", "chapter:#{chapters[1].id}",
                                                                           "chapter:#{chapters[2].id}")
      expect(exam.exam_questions.pluck(:position)).to eq((1..45).to_a)
    end

    it 'persists the rule as a SelectionRule and pins the current question version and default marks' do
      generate(selection(count: 10))
      rule = exam.selection_rules.sole
      expect(rule.exam_part_id).to eq(part.id)
      expect(rule.config['count']).to eq(10)
      eq = exam.exam_questions.first
      expect(eq.question_version_id).to eq(eq.question.current_version_id)
      expect(eq.marks).to eq(4)
      expect(eq.negative_marks).to eq(0)
      expect(exam.reload.selection_mode).to eq('random')
    end

    it 'applies negative marks to new questions when negative marking is on (not for numerical when numerical_negative is off)' do
      exam.update!(negative_marking: true, negative_marks: 1)
      bank(topics[0], easy: 0)
      create(:xb_question, :numerical, topic: topics[0])
      generate(selection(count: 100, scope: { level: 'topic', ids: [topics[0].id] }, fallback: 'accept_fewer'))
      numerical = exam.exam_questions.joins(:question).where(questions: { answer_type: 'numerical' }).first
      single = exam.exam_questions.joins(:question).where(questions: { answer_type: 'single' }).first
      expect(single.negative_marks).to eq(1)
      expect(numerical.negative_marks).to eq(0)
    end

    it 'honours the difficulty mix exactly (30/50/20 of 20)' do
      generate(selection(count: 20, difficulty_mix: { mode: 'percent', easy: 30, medium: 50, hard: 20 }))
      counts = exam.exam_questions.includes(:question).group_by { |eq| eq.question.difficulty }.transform_values(&:size)
      expect(counts).to eq('easy' => 6, 'medium' => 10, 'hard' => 4)
    end

    it 'respects nested chapter -> topic distributions' do
      topic2 = create(:topic, chapter: chapters[0])
      bank(topic2, medium: 10)
      generate(selection(count: 10, scope: { level: 'chapter', ids: [chapters[0].id] },
                         distribution: { level: 'topic', mode: 'count', items: [{ id: topics[0].id, value: 4 }, { id: topic2.id, value: 6 }] }))
      counts = exam.exam_questions.includes(:question).group_by { |eq| eq.question.topic_id }.transform_values(&:size)
      expect(counts).to eq(topics[0].id => 4, topic2.id => 6)
    end

    it 'never reuses questions already in the exam and counts them toward the part total' do
      manual = Question.where(topic: topics[0]).limit(5).to_a
      manual.each { |q| create(:xb_exam_question, exam: exam, exam_part: part, question: q, source: 'manual') }
      generate(selection(count: 12, scope: { level: 'topic', ids: [topics[0].id] }))
      expect(exam.exam_questions.count).to eq(12)
      expect(exam.exam_questions.where(source: 'random').count).to eq(7)
      expect(exam.exam_questions.pluck(:question_id).uniq.size).to eq(12)
    end

    it 'applies the filters: exclusions, tags, sources and target exams' do
      tagged = Question.where(topic: topics[1]).limit(4)
      tagged.each { |q| q.update!(tags: ['pyq'], source: 'NEET 2020') }
      target = create(:target_exam)
      tagged.first(2).each { |q| q.target_exams << target }
      excluded = tagged.first.id
      generate(selection(count: 3, filters: { tags: ['pyq'], exclude_question_ids: [excluded] }))
      expect(exam.exam_questions.pluck(:question_id)).to all(satisfy { |id| tagged.map(&:id).include?(id) && id != excluded })
      exam.exam_questions.destroy_all
      generate(selection(count: 1, filters: { target_exam_ids: [target.id], sources: ['NEET 2020'], exclude_tags: ['other'] }))
      expect(Question.find(exam.exam_questions.first.question_id).target_exams).to include(target)
    end

    it 'skips questions used by recent published exams of the same batch' do
      other = create(:xb_exam, status: 'published', window_start_at: 3.days.ago, hard_end_at: 3.days.ago + 2.hours,
                               published_at: 4.days.ago)
      other_part = create(:xb_part, exam: other, subject: subject_record)
      batch = create(:batch)
      student = create(:student_user, batch: batch)
      ExamStudent.create!(exam: other, student: student)
      used = Question.where(topic: topics[0]).limit(30)
      used.each { |q| create(:xb_exam_question, exam: other, exam_part: other_part, question: q) }
      generate(selection(count: 40, scope: { level: 'topic', ids: [topics[0].id] }, fallback: 'accept_fewer',
                         filters: { exclude_recently_used: { days: 30, batch_ids: [batch.id] } }))
      expect(exam.exam_questions.pluck(:question_id) & used.map(&:id)).to be_empty
      expect(exam.exam_questions.count).to eq(10)
    end

    it 'prefers the least used questions' do
      Question.where(topic: topics[0]).order(:id).limit(30).update_all(usage_count: 5) # rubocop:disable Rails/SkipsModelValidations
      fresh = Question.where(topic: topics[0]).where(usage_count: 0).pluck(:id)
      generate(selection(count: 10, scope: { level: 'topic', ids: [topics[0].id] }, filters: { prefer_least_used: true }))
      expect(exam.exam_questions.pluck(:question_id)).to all(satisfy { |id| fresh.include?(id) })
    end

    it 'ignores subjective, draft and unusable questions' do
      create(:xb_question, :subjective, topic: topics[2])
      create(:xb_question, :draft, topic: topics[2])
      before = Question.usable_in_exams.where(topic: topics[2]).count
      generate(selection(count: before, scope: { level: 'topic', ids: [topics[2].id] }))
      expect(Question.where(id: exam.exam_questions.select(:question_id)).where.not(status: 'ready')).to be_empty
    end

    it 'rolls everything back when a rule cannot be met' do
      expect { generate(selection(count: 500)) }.to raise_error(Exams::Selection::InsufficientPool)
      expect(exam.exam_questions.count).to eq(0)
      expect(exam.selection_rules.count).to eq(0)
    end

    it 'rejects a non-draft exam' do
      exam.update_columns(status: 'published') # rubocop:disable Rails/SkipsModelValidations
      expect { generate(selection(count: 5)) }.to raise_error(UnprocessableError, /frozen/)
    end
  end

  describe 'hybrid generation (45 manual + 45 random)' do
    before do
      fill_bank
      manual_counts = [6, 20, 19]
      topics.each_with_index do |t, i|
        Question.where(topic: t).limit(manual_counts[i]).each do |q|
          create(:xb_exam_question, exam: exam, exam_part: part, question: q, source: 'manual')
        end
      end
    end

    it 'measures percentages on the whole part and only fills the gap' do
      results = generate(selection(count: 90, distribution_basis: 'whole_exam',
                                   distribution: { level: 'chapter', mode: 'percent', items: chapters.zip([40, 35, 25]).map do |c, v|
                                     { id: c.id, value: v }
                                   end }))
      expect(results.first.to_generate).to eq(45)
      expect(results.first.created.size).to eq(45)
      by_chapter = exam.exam_questions.includes(:question).group_by { |eq| eq.question.chapter_id }.transform_values(&:size)
      expect(by_chapter).to eq(chapters[0].id => 36, chapters[1].id => 32, chapters[2].id => 22)
      expect(exam.exam_questions.where(source: 'manual').count).to eq(45)
      expect(exam.reload.selection_mode).to eq('hybrid')
      expect(exam.exam_questions.pluck(:question_id).uniq.size).to eq(90)
    end

    it 'with the default basis the percentages apply to the generated 45 only' do
      generate(selection(count: 90, distribution: { level: 'chapter', mode: 'percent', items: chapters.zip([40, 35, 25]).map do |c, v|
        { id: c.id, value: v }
      end }))
      random = exam.exam_questions.where(source: 'random').includes(:question).group_by do |eq|
        eq.question.chapter_id
      end.transform_values(&:size)
      expect(random).to eq(chapters[0].id => 18, chapters[1].id => 16, chapters[2].id => 11)
    end
  end

  describe 'regenerate' do
    before { fill_bank }

    it 're-picks only unlocked random questions and keeps locked and manual ones' do
      generate(selection(count: 20, scope: { level: 'topic', ids: [topics[0].id] }))
      kept = exam.exam_questions.order(:position).first(5)
      kept.each { |eq| eq.update!(locked: true) }
      manual = Question.where(topic: topics[1]).first
      create(:xb_exam_question, exam: exam, exam_part: part, question: manual, source: 'manual')
      old_unlocked = exam.exam_questions.where(locked: false, source: 'random').pluck(:question_id)

      Exams::Selection::Regenerate.call(exam: exam, user: admin, rng: rng)

      expect(exam.exam_questions.where(locked: true).pluck(:id)).to match_array(kept.map(&:id))
      expect(exam.exam_questions.where(source: 'manual').pluck(:question_id)).to eq([manual.id])
      expect(exam.exam_questions.count).to eq(21)
      new_unlocked = exam.exam_questions.where(locked: false, source: 'random').pluck(:question_id)
      expect(new_unlocked.size).to eq(15)
      expect(new_unlocked & old_unlocked).to be_empty
    end

    it 'fails without stored rules' do
      expect { Exams::Selection::Regenerate.call(exam: exam, user: admin) }.to raise_error(UnprocessableError, /no stored selection rules/)
    end
  end

  describe 'fallback' do
    let(:rule) do
      selection(count: 6, scope: { level: 'topic', ids: [topics[0].id] }, difficulty_mix: { mode: 'count', hard: 6 })
    end

    before do
      bank(topics[0], hard: 2, medium: 10, easy: 10)
      bank(topics[1], hard: 10)
    end

    it 'none: refuses with the shortage per cell' do
      expect { generate(rule) }.to raise_error(Exams::Selection::InsufficientPool) { |e|
        expect(e.shortages.first).to include(key: 'scope|hard', needed: 6, available: 2, missing: 4)
        expect(e.message).to include('need 6, available 2')
      }
    end

    it 'accept_fewer: picks what exists' do
      generate(rule.merge(fallback: 'accept_fewer'))
      expect(exam.exam_questions.count).to eq(2)
    end

    it 'neighbour_difficulty: fills from the nearest difficulty in the same topic' do
      generate(rule.merge(fallback: 'neighbour_difficulty'))
      diffs = exam.exam_questions.includes(:question).map { |eq| eq.question.difficulty }.tally
      expect(diffs).to eq('hard' => 2, 'medium' => 4)
      expect(exam.exam_questions.pluck(:rule_key).uniq).to eq(['scope|hard'])
    end

    it 'same_chapter: widens a topic slice to its chapter' do
      topic_b = create(:topic, chapter: chapters[0])
      bank(topic_b, hard: 10)
      other_rule = selection(count: 6, scope: { level: 'chapter', ids: [chapters[0].id] }, fallback: 'same_chapter',
                             distribution: { level: 'topic', mode: 'count', items: [{ id: topics[0].id, value: 6 }] },
                             difficulty_mix: { mode: 'count', hard: 6 })
      generate(other_rule)
      expect(exam.exam_questions.count).to eq(6)
      topics_used = exam.exam_questions.includes(:question).map { |eq| eq.question.topic_id }.tally
      expect(topics_used[topics[0].id]).to eq(6 - topics_used.fetch(topic_b.id, 0))
      expect(topics_used.keys).to all(satisfy { |id| [topics[0].id, topic_b.id].include?(id) })
    end
  end

  describe 'replace' do
    before { fill_bank }

    it 'picks another question from the same rule cell and keeps position, part and lock' do
      generate(selection(count: 12, distribution: { level: 'chapter', mode: 'count', items: chapters.map { |c| { id: c.id, value: 4 } } },
                         difficulty_mix: { mode: 'count', easy: 4, medium: 4, hard: 4 }))
      target = exam.exam_questions.includes(:question).find { |eq| eq.rule_key.end_with?('|hard') }
      target.update!(locked: true)
      old_question = target.question
      pos = target.position

      replaced = Exams::Selection::Replace.call(exam: exam, user: admin, exam_question_id: target.id, mode: 'random', rng: rng)

      expect(replaced.id).to eq(target.id)
      expect(replaced.question_id).not_to eq(old_question.id)
      expect(replaced.question.chapter_id).to eq(old_question.chapter_id)
      expect(replaced.question.difficulty).to eq('hard')
      expect(replaced).to have_attributes(position: pos, exam_part_id: part.id, locked: true, source: 'random', rule_key: target.rule_key)
      expect(exam.exam_questions.pluck(:question_id).uniq.size).to eq(12)
    end

    it 'respects the rule filters of the cell (only tagged questions) when replacing' do
      Question.where(topic: topics[0], difficulty: 'easy').limit(4).update_all(tags: ['pyq']) # rubocop:disable Rails/SkipsModelValidations
      tagged_ids = Question.where(topic: topics[0], difficulty: 'easy').where("'pyq' = ANY(tags)").pluck(:id)
      generate(selection(count: 2, scope: { level: 'topic', ids: [topics[0].id] }, difficulty_mix: { mode: 'count', easy: 2 }, filters: { tags: ['pyq'] }))
      target = exam.exam_questions.order(:position).first
      Exams::Selection::Replace.call(exam: exam, user: admin, exam_question_id: target.id, mode: 'random', rng: rng)
      expect(tagged_ids).to include(target.reload.question_id)
      expect(exam.exam_questions.pluck(:question_id)).to all(satisfy { |id| tagged_ids.include?(id) })
    end

    it 'falls back to the same chapter and difficulty for a manual question' do
      q = Question.where(topic: topics[1], difficulty: 'easy').first
      eq = create(:xb_exam_question, exam: exam, exam_part: part, question: q, source: 'manual')
      replaced = Exams::Selection::Replace.call(exam: exam, user: admin, exam_question_id: eq.id, mode: 'random', rng: rng)
      expect(replaced.question).to have_attributes(chapter_id: q.chapter_id, difficulty: 'easy')
      expect(replaced.question_id).not_to eq(q.id)
      expect(replaced.source).to eq('random')
    end

    it 'fails when nothing else matches' do
      only = create(:xb_question, topic: create(:topic), difficulty: 'hard')
      eq = create(:xb_exam_question, exam: exam, exam_part: part, question: only)
      expect do
        Exams::Selection::Replace.call(exam: exam, user: admin, exam_question_id: eq.id,
                                       mode: 'random')
      end.to raise_error(UnprocessableError, /No other question/)
    end

    it 'swaps in a given question manually (and rejects duplicates / subjective ones)' do
      q = Question.where(topic: topics[0]).first
      eq = create(:xb_exam_question, exam: exam, exam_part: part, question: Question.where(topic: topics[1]).first, locked: true)
      new_q = Question.where(topic: topics[2]).first
      replaced = Exams::Selection::Replace.call(exam: exam, user: admin, exam_question_id: eq.id, mode: 'manual', question_id: new_q.id)
      expect(replaced).to have_attributes(question_id: new_q.id, source: 'manual', rule_key: nil, locked: true,
                                          question_version_id: new_q.current_version_id)
      expect { Exams::Selection::Replace.call(exam: exam, user: admin, exam_question_id: eq.id, mode: 'manual', question_id: new_q.id) }
        .to raise_error(UnprocessableError, /already in this exam/)
      subjective = create(:xb_question, :subjective, topic: topics[0])
      expect { Exams::Selection::Replace.call(exam: exam, user: admin, exam_question_id: eq.id, mode: 'manual', question_id: subjective.id) }
        .to raise_error(UnprocessableError, /not ready or is not objective/)
      expect(q).to be_present
    end
  end

  describe 'teacher scope' do
    let(:teacher) { create(:user, :teacher) }
    let(:teacher_exam) { create(:xb_exam, creator: teacher, total_questions: 5) }
    let!(:teacher_part) { create(:xb_part, exam: teacher_exam, subject: subject_record, question_count: 5) }

    before do
      fill_bank
      teacher.teacher_subjects.create!(subject: subject_record)
    end

    it 'generates inside the teacher subjects' do
      Exams::Selection::Generate.call(exam: teacher_exam, user: teacher,
                                      selections: [{ part_id: teacher_part.id, count: 5, scope: { level: 'subject', ids: [subject_record.id] } }])
      expect(teacher_exam.exam_questions.count).to eq(5)
    end

    it 'refuses subjects the teacher does not teach' do
      teacher.teacher_subjects.destroy_all
      expect do
        Exams::Selection::Generate.call(exam: teacher_exam, user: teacher,
                                        selections: [{ part_id: teacher_part.id, count: 5, scope: { level: 'subject', ids: [subject_record.id] } }])
      end.to raise_error(CanCan::AccessDenied)
    end

    it 'refuses exams created by someone else' do
      expect { Exams::Selection::Generate.call(exam: exam, user: teacher, selections: [selection(count: 5)]) }.to raise_error(CanCan::AccessDenied)
    end
  end

  describe 'summary' do
    it 'compares current counts with the rule targets' do
      fill_bank
      generate(selection(count: 30, distribution: { level: 'chapter', mode: 'count', items: chapters.map { |c| { id: c.id, value: 10 } } },
                         difficulty_mix: { mode: 'percent', easy: 30, medium: 50, hard: 20 }))
      exam.exam_questions.first.destroy!
      summary = Exams::Selection::Summary.call(exam: exam)
      p1 = summary[:parts].first
      expect(p1).to include(target_count: 90, selected_count: 29, random_count: 29)
      expect(p1[:by_chapter].sum { |r| r[:target] }).to eq(30)
      expect(p1[:by_chapter].sum { |r| r[:selected] }).to eq(29)
      expect(p1[:by_difficulty].pluck(:target)).to eq([9, 15, 6])
      expect(p1[:by_section].first).to include(id: world[:section].id, target: 30, selected: 29)
      expect(p1[:cells].count { |c| c[:status] == 'short' }).to eq(1)
    end
  end
end
# rubocop:enable Layout/LineLength, RSpec/MultipleMemoizedHelpers
