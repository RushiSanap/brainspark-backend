module Analytics
  # Part / section / chapter / topic / question breakdown of an exam.
  #
  # Per question the heavy lifting is one GROUP BY over the responses of the counted attempts; part, section,
  # chapter and topic rows are rolled up from those per-question rows.
  #
  #   attempted = correct + wrong + partial       skipped = examinees x questions - attempted - dropped
  #   attempt_rate = attempted / (examinees x questions - dropped) * 100
  #   accuracy = correct / attempted * 100        avg_score = marks awarded in the item / examinees
  #   avg_time_seconds = mean time_spent_seconds over responses with time > 0
  class ExamBreakdown < BaseService
    LEVELS = %w[part section chapter topic question].freeze
    NUMERIC_BUCKETS = 5
    T = Thresholds
    EMPTY_ROW = { correct: 0, wrong: 0, partial: 0, dropped: 0, marks_total: 0.0, time_total: 0, time_n: 0 }.freeze

    def initialize(exam:, level:, filters: Filters.new)
      super()
      @exam = exam
      @level = level.to_s
      @filters = filters
      raise UnprocessableError, "level must be one of #{LEVELS.join(', ')}" unless LEVELS.include?(@level)
    end

    def call
      items = build_items
      flag_weak(items)
      { exam: { id: @exam.id, title: @exam.title }, level: @level, filters: @filters.to_h, examinees: examinees, items: items }
    end

    private

    def scope
      @scope ||= ResultScope.new(exam_ids: @exam.id, filters: @filters)
    end

    def examinees
      @examinees ||= scope.relation.count
    end

    def exam_questions
      @exam_questions ||= @exam.exam_questions.includes(:exam_part, question: %i[subject section chapter topic]).to_a
    end

    def build_items
      return question_items if @level == 'question'

      groups = exam_questions.group_by { |exam_question| group_key(exam_question) }
      items = groups.map do |(id, name, parent), questions_in_item|
        base_item(questions_in_item).merge(id: id, name: name, parent: parent)
      end
      @level == 'part' ? items : items.sort_by { |i| [i[:name].to_s.downcase, i[:id]] }
    end

    def group_key(exam_question)
      q = exam_question.question
      case @level
      when 'part' then [exam_question.exam_part_id, exam_question.exam_part.name, exam_question.exam_part.subject&.name]
      when 'section' then [q.section_id, q.section.name, q.subject.name]
      when 'chapter' then [q.chapter_id, q.chapter.name, q.section.name]
      else [q.topic_id, q.topic.name, q.chapter.name]
      end
    end

    # Counters and rates for a group of exam questions.
    def base_item(questions_in_item) # rubocop:disable Metrics/AbcSize
      rows = questions_in_item.map { |exam_question| stats.fetch(exam_question.id, EMPTY_ROW) }
      sum = ->(key) { rows.sum { |r| r[key] } }
      correct = sum.call(:correct)
      attempted = correct + sum.call(:wrong) + sum.call(:partial)
      dropped = sum.call(:dropped)
      slots = examinees * questions_in_item.size
      max_score = questions_in_item.sum { |exam_question| exam_question.marks.to_f }
      time_n = sum.call(:time_n)
      {
        question_count: questions_in_item.size, max_score: max_score.round(2),
        attempted: attempted, correct: correct, wrong: sum.call(:wrong), partial: sum.call(:partial),
        skipped: [slots - attempted - dropped, 0].max, dropped: dropped,
        attempt_rate: pct(attempted, slots - dropped), accuracy: pct(correct, attempted),
        avg_score: ratio(sum.call(:marks_total), examinees, 2),
        avg_score_pct: pct(sum.call(:marks_total), examinees * max_score),
        avg_time_seconds: ratio(sum.call(:time_total), time_n, 1), weak: false
      }
    end

    def stats
      @stats ||= Response.connection.select_all(
        Response.where(attempt_id: scope.attempt_ids).group(:exam_question_id).select(Arel.sql(<<~SQL.squish)).to_sql
          responses.exam_question_id,
          COUNT(*) FILTER (WHERE outcome = 'correct') AS correct,
          COUNT(*) FILTER (WHERE outcome = 'wrong') AS wrong,
          COUNT(*) FILTER (WHERE outcome = 'partial') AS partial,
          COUNT(*) FILTER (WHERE outcome = 'dropped') AS dropped,
          COALESCE(SUM(marks_awarded), 0) AS marks_total,
          COALESCE(SUM(time_spent_seconds) FILTER (WHERE time_spent_seconds > 0), 0) AS time_total,
          COUNT(*) FILTER (WHERE time_spent_seconds > 0) AS time_n
        SQL
      ).to_h do |r|
        [r['exam_question_id'].to_i,
         { correct: r['correct'].to_i, wrong: r['wrong'].to_i, partial: r['partial'].to_i, dropped: r['dropped'].to_i,
           marks_total: r['marks_total'].to_f, time_total: r['time_total'].to_i, time_n: r['time_n'].to_i }]
      end
    end

    # --- question level ---------------------------------------------------------------------

    def question_items
      preload_question_payloads
      exam_questions.each_with_index.map do |exam_question, idx|
        number = idx + 1
        item = base_item([exam_question]).merge(id: exam_question.id, exam_question_id: exam_question.id,
                                                question_id: exam_question.question_id, number: number, name: "Q#{number}",
                                                parent: exam_question.exam_part.name)
        item.merge(question_extras(exam_question, item))
      end
    end

    def question_extras(exam_question, item) # rubocop:disable Metrics/AbcSize
      q = exam_question.question
      key = exam_question.effective_key
      p_index = examinees.positive? ? (item[:correct].to_f / examinees).round(3) : nil
      d_index = discrimination_index(exam_question)
      {
        part: { id: exam_question.exam_part_id, name: exam_question.exam_part.name },
        subject: q.subject.name, section: q.section.name, chapter: q.chapter.name, topic: q.topic.name,
        chapter_id: q.chapter_id, topic_id: q.topic_id,
        answer_type: q.answer_type, difficulty: q.difficulty, marks: exam_question.marks.to_f,
        negative_marks: exam_question.negative_marks.to_f,
        dropped_mode: exam_question.dropped_mode, key_changed: exam_question.key_override.present?,
        key: key_payload(exam_question, key),
        difficulty_index: p_index, discrimination_index: d_index,
        flags: flags(item, d_index),
        option_distribution: option_distribution(exam_question, key, item[:skipped]),
        numeric_distribution: numeric_distribution(exam_question),
        question: StudentQuestionSerializer.new(exam_question.question_version, exam_question: exam_question, number: item[:number],
                                                                                include_key: true).as_json
      }
    end

    # correct_options is the effective key; accepted_options are the extra labels an objection added to a single-answer key.
    def key_payload(exam_question, key)
      original = exam_question.question_version.correct_options.to_a.sort
      { correct_options: key[:correct_options], original_correct_options: original,
        accepted_options: exam_question.question.answer_type_single? ? key[:correct_options].to_a - original : [],
        numeric_answer: key[:numeric_answer]&.to_f, numeric_min: key[:numeric_min]&.to_f, numeric_max: key[:numeric_max]&.to_f }
    end

    def preload_question_payloads
      ActiveRecord::Associations::Preloader.new(
        records: exam_questions,
        associations: { question_version: [:options, { question_image_attachment: :blob }, { solution_image_attachment: :blob },
                                           { reference_images_attachments: :blob }, { options: { image_attachment: :blob } }] }
      ).call
    end

    def flags(item, d_index) # rubocop:disable Metrics/CyclomaticComplexity
      list = []
      list << 'most_skipped' if examinees >= T::MIN_SAMPLE && item[:skipped].to_f / examinees >= T::MOST_SKIPPED_RATE
      list << 'most_wrong' if item[:attempted] >= T::MIN_SAMPLE && item[:wrong].to_f / item[:attempted] >= T::MOST_WRONG_RATE
      list << 'negative_discrimination' if examinees >= T::MIN_SAMPLE && d_index && d_index < T::NEGATIVE_DISCRIMINATION
      list
    end

    # D = p(upper group) - p(lower group); groups are the top / bottom round(27% of examinees) by score.
    def discrimination_index(exam_question)
      return nil if examinees < 2

      row = discrimination_rows[exam_question.id]
      return nil unless row

      group = discrimination_group_size
      ((row[:upper].to_f / group) - (row[:lower].to_f / group)).round(3)
    end

    def discrimination_group_size
      [(examinees * T::DISCRIMINATION_GROUP).round, 1].max
    end

    def discrimination_rows
      @discrimination_rows ||= begin
        size = discrimination_group_size
        ranked = scope.relation.unscope(:order).select(
          'results.attempt_id',
          'ROW_NUMBER() OVER (ORDER BY results.score DESC, results.attempt_id ASC) AS rn_top',
          'ROW_NUMBER() OVER (ORDER BY results.score ASC, results.attempt_id DESC) AS rn_bottom'
        ).to_sql
        sql = <<~SQL.squish
          SELECT r.exam_question_id,
                 COUNT(*) FILTER (WHERE ranked.rn_top <= #{size} AND r.outcome = 'correct') AS upper,
                 COUNT(*) FILTER (WHERE ranked.rn_bottom <= #{size} AND r.outcome = 'correct') AS lower
          FROM responses r JOIN (#{ranked}) ranked ON ranked.attempt_id = r.attempt_id
          GROUP BY r.exam_question_id
        SQL
        Response.connection.select_all(sql).to_h do |r|
          [r['exam_question_id'].to_i, { upper: r['upper'].to_i, lower: r['lower'].to_i }]
        end
      end
    end

    def option_distribution(exam_question, key, skipped)
      return [] unless exam_question.question.answer_type_single? || exam_question.question.answer_type_multiple?

      counts = option_counts[exam_question.id] || {}
      right = key[:correct_options].to_a
      labels = exam_question.question_version.option_labels
      rows = labels.map do |label|
        { label: label, count: counts.fetch(label, 0), percent: pct(counts.fetch(label, 0), examinees), correct: right.include?(label) }
      end
      rows << { label: 'skipped', count: skipped, percent: pct(skipped, examinees), correct: false }
    end

    # { exam_question_id => { 'A' => count } }
    def option_counts
      @option_counts ||= begin
        sql = <<~SQL.squish
          SELECT r.exam_question_id, opt AS label, COUNT(*) AS n
          FROM responses r CROSS JOIN LATERAL unnest(r.selected_options) AS opt
          WHERE r.attempt_id IN (#{scope.attempt_ids.to_sql})
          GROUP BY r.exam_question_id, opt
        SQL
        Response.connection.select_all(sql).each_with_object({}) do |r, acc|
          (acc[r['exam_question_id'].to_i] ||= {})[r['label']] = r['n'].to_i
        end
      end
    end

    def numeric_distribution(exam_question) # rubocop:disable Metrics/AbcSize
      return [] unless exam_question.question.answer_type_numerical?

      values = numeric_values[exam_question.id]
      return [] if values.blank?

      distinct = values.keys.sort
      return distinct.map { |v| bucket(v, v, values[v]) } if distinct.size <= NUMERIC_BUCKETS

      lo = distinct.first
      width = (distinct.last - lo) / NUMERIC_BUCKETS
      buckets = Array.new(NUMERIC_BUCKETS) { |i| [lo + (i * width), lo + ((i + 1) * width), 0] }
      values.each do |v, n|
        idx = [((v - lo) / width).floor, NUMERIC_BUCKETS - 1].min
        buckets[idx][2] += n
      end
      buckets.map { |from, to, n| bucket(from, to, n) }
    end

    def bucket(from, to, count)
      label = from == to ? fmt(from) : "#{fmt(from)} to #{fmt(to)}"
      { label: label, from: from.to_f, to: to.to_f, count: count, percent: pct(count, examinees) }
    end

    def fmt(value)
      value.to_f.round(4).to_s.delete_suffix('.0')
    end

    # { exam_question_id => { BigDecimal value => count } }
    def numeric_values
      @numeric_values ||= begin
        sql = <<~SQL.squish
          SELECT exam_question_id, numeric_value, COUNT(*) AS n FROM responses
          WHERE attempt_id IN (#{scope.attempt_ids.to_sql}) AND numeric_value IS NOT NULL
          GROUP BY exam_question_id, numeric_value
        SQL
        Response.connection.select_all(sql).each_with_object({}) do |r, acc|
          (acc[r['exam_question_id'].to_i] ||= {})[BigDecimal(r['numeric_value'].to_s)] = r['n'].to_i
        end
      end
    end

    # --- weak flag --------------------------------------------------------------------------

    # Bottom quartile (by accuracy) of the items with at least MIN_SAMPLE attempts: ceil(25%) of them, ties at the cut-off included.
    def flag_weak(items)
      eligible = items.select { |i| i[:attempted] >= T::MIN_SAMPLE && i[:accuracy] }
      return if eligible.size < 2

      take = (eligible.size * T::WEAK_FRACTION).ceil
      cutoff = eligible.pluck(:accuracy).sort[take - 1]
      eligible.each { |i| i[:weak] = i[:accuracy] <= cutoff }
    end

    def pct(part, whole)
      whole.to_f.positive? ? (part.to_f * 100 / whole).round(2) : nil
    end

    def ratio(part, whole, digits)
      whole.to_f.positive? ? (part.to_f / whole).round(digits) : nil
    end
  end
end
