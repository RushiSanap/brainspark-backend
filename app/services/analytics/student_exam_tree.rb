module Analytics
  # One exam's answers for one student, grouped subject > section > chapter > topic. A question with no section, chapter or
  # topic is counted under "Untagged". Only the attempt that counts for the student is used (see CountedAttempts).
  class StudentExamTree < BaseService
    LEVELS = %w[subject section chapter topic].freeze

    def initialize(access:, student:, exam_id:)
      super()
      @access = access
      @student = student
      @exam_id = exam_id
    end

    def call
      exam = @access.exam_scope.find(@exam_id)
      rows = Result.connection.select_all(sql(exam)).to_a
      tree = group(rows)
      attempted = rows.size
      correct = rows.count { |r| r['outcome'] == 'correct' }
      {
        exam: { id: exam.id, title: exam.title, date: exam.window_start_at&.in_time_zone&.iso8601 },
        levels: LEVELS,
        totals: { attempted: attempted, correct: correct, accuracy: pct(correct, attempted) },
        nodes: serialize(tree, 0),
        questions: questions(rows)
      }
    end

    private

    def sql(exam)
      tree_sql(CountedAttempts.subquery(exam_ids: [exam.id], student_id: @student.id).to_sql)
    end

    # The answers of the counted attempts (given as SQL), one row per answered question.
    def tree_sql(attempts)
      <<~SQL.squish
        SELECT rsp.outcome, eq.id AS exam_question_id, eq.position, q.code,
               q.subject_id, sub.name AS subject_name,
               q.section_id, sec.name AS section_name,
               q.chapter_id, ch.name AS chapter_name,
               q.topic_id, tp.name AS topic_name
        FROM responses rsp
        JOIN exam_questions eq ON eq.id = rsp.exam_question_id
        JOIN questions q ON q.id = eq.question_id
        LEFT JOIN subjects sub ON sub.id = q.subject_id
        LEFT JOIN sections sec ON sec.id = q.section_id
        LEFT JOIN chapters ch ON ch.id = q.chapter_id
        LEFT JOIN topics tp ON tp.id = q.topic_id
        WHERE rsp.attempt_id IN (#{attempts})
          AND rsp.outcome IN ('correct', 'wrong', 'partial')
      SQL
    end

    # A nested hash per level: { id_or_0 => { id:, name:, attempted:, correct:, children: {} } }.
    def group(rows)
      roots = {}
      rows.each do |r|
        level = roots
        LEVELS.each do |lvl|
          id = r["#{lvl}_id"]
          node = (level[id || 0] ||= { id: id, name: r["#{lvl}_name"] || 'Untagged', attempted: 0, correct: 0, children: {} })
          node[:attempted] += 1
          node[:correct] += 1 if r['outcome'] == 'correct'
          level = node[:children]
        end
      end
      roots
    end

    def serialize(nodes, depth)
      nodes.values.sort_by { |n| n[:name].to_s.downcase }.map do |n|
        { id: n[:id], name: n[:name], level: LEVELS[depth], attempted: n[:attempted], correct: n[:correct],
          accuracy: pct(n[:correct], n[:attempted]), children: serialize(n[:children], depth + 1) }
      end
    end

    # Each question the student answered, in exam order, with its place in the syllabus (ids for linking, names for display).
    def questions(rows)
      rows.sort_by { |r| r['position'].to_i }.map { |r| question_row(r) }
    end

    def question_row(row)
      places = LEVELS.to_h { |lvl| [lvl.to_sym, row["#{lvl}_name"] || 'Untagged'] }
      ids = LEVELS.to_h { |lvl| [:"#{lvl}_id", row["#{lvl}_id"]&.to_i] }
      { exam_question_id: row['exam_question_id'].to_i, position: row['position'].to_i, code: row['code'],
        outcome: row['outcome'] }.merge(ids, places)
    end

    def pct(correct, attempted)
      attempted.zero? ? nil : (correct * 100.0 / attempted).round(2)
    end
  end
end
