module Questions
  # Question bank filtering and sorting. `filtered` is the relation used both for the list and for the facet counts,
  # so the numbers on the filter panel always match the list.
  class Search
    SORTS = {
      'created_at' => 'questions.created_at',
      'last_used_at' => 'questions.last_used_at',
      'usage_count' => 'questions.usage_count',
      'accuracy' => '(questions.correct_count * 100.0 / NULLIF(questions.attempt_count, 0))',
      'difficulty' => "CASE questions.difficulty WHEN 'easy' THEN 1 WHEN 'medium' THEN 2 ELSE 3 END"
    }.freeze

    attr_reader :params

    # `user` limits the result to the questions they may see (a teacher: their subjects only).
    def initialize(params, user:)
      @user = user
      @params = params.respond_to?(:to_unsafe_h) ? params.to_unsafe_h.with_indifferent_access : params.to_h.with_indifferent_access
    end

    # Taxonomy filters as lists, e.g. chapter_ids: [1, 2].
    def taxonomy_ids(level)
      list("#{level}_ids", "#{level}_id").map(&:to_i)
    end

    def filtered
      @filtered ||= begin
        scope = Access.visible(@user, Question.listed)
        scope = taxonomy(scope)
        scope = attributes(scope)
        scope = relations(scope)
        scope = usage(scope)
        text_search(scope)
      end
    end

    def sorted
      key = SORTS.key?(params[:sort].to_s) ? params[:sort].to_s : 'created_at'
      dir = params[:dir].to_s.downcase == 'asc' ? 'ASC' : 'DESC'
      filtered.order(Arel.sql("#{SORTS[key]} #{dir} NULLS LAST"), id: :desc)
    end

    private

    def list(*keys)
      keys.flat_map { |k| Array(params[k]) }.flat_map { |v| v.is_a?(String) ? v.split(',') : v }.map { |v| v.to_s.strip }.compact_blank.uniq
    end

    def boolean(key)
      params.key?(key) && params[key].present? ? ActiveModel::Type::Boolean.new.cast(params[key]) : nil
    end

    # A bare date as an upper bound means "through the end of that day".
    def time(key, upper: false)
      value = params[key].presence&.to_s
      return nil unless value

      parsed = Time.zone.parse(value)
      raise ArgumentError unless parsed

      upper && value.match?(/\A\d{4}-\d{2}-\d{2}\z/) ? parsed.end_of_day : parsed
    rescue ArgumentError
      raise UnprocessableError, "#{key} is not a valid date."
    end

    def taxonomy(scope)
      %w[subject section chapter topic].each do |level|
        ids = taxonomy_ids(level)
        scope = scope.where("#{level}_id" => ids) if ids.any?
      end
      scope
    end

    def attributes(scope) # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      scope = scope.where(difficulty: list('difficulty', 'difficulties')) if list('difficulty', 'difficulties').any?
      scope = scope.where(nature: list('nature')) if list('nature').any?
      scope = scope.where(answer_type: list('answer_type', 'answer_types')) if list('answer_type', 'answer_types').any?
      scope = status_filter(scope)
      if params[:source].present?
        scope = scope.where('questions.source ILIKE ?',
                            "%#{Question.sanitize_sql_like(params[:source].to_s.strip)}%")
      end
      scope = scope.where(year: list('year', 'years').map(&:to_i)) if list('year', 'years').any?
      scope = scope.where('? = ANY (questions.tags)', params[:tag].to_s.strip) if params[:tag].present?
      scope = scope.where(created_by_id: list('created_by_id', 'created_by_ids')) if list('created_by_id', 'created_by_ids').any?
      scope = scope.where(created_at: time(:created_from)..) if params[:created_from].present?
      scope = scope.where(created_at: ..time(:created_to, upper: true)) if params[:created_to].present?
      scope
    end

    # Archived questions are hidden unless asked for (status[]=archived or include_archived=true).
    def status_filter(scope)
      statuses = list('status', 'statuses')
      return scope.where(status: statuses) if statuses.any?

      boolean(:include_archived) ? scope : scope.where.not(status: 'archived')
    end

    def relations(scope)
      exam_ids = list('target_exam_ids', 'target_exam_id')
      scope = scope.where(id: QuestionTargetExam.where(target_exam_id: exam_ids).select(:question_id)) if exam_ids.any?
      scope = scope.where(id: QuestionGrade.where(grade_id: params[:grade_id]).select(:question_id)) if params[:grade_id].present?
      scope = scope.where(id: list('ids')) if list('ids').any?
      scope = scope.where.not(id: list('exclude_ids')) if list('exclude_ids').any?
      scope = scope.usable_in_exams if boolean(:usable_in_exams)
      scope
    end

    def usage(scope)
      used = boolean(:used)
      scope = scope.where(used ? 'questions.usage_count > 0' : 'questions.usage_count = 0') unless used.nil?
      if params[:last_used_before].present?
        scope = scope.where('questions.last_used_at IS NULL OR questions.last_used_at < ?',
                            time(:last_used_before))
      end
      accuracy = '(questions.correct_count * 100.0 / NULLIF(questions.attempt_count, 0))'
      scope = scope.where("questions.attempt_count > 0 AND #{accuracy} >= ?", params[:accuracy_min].to_f) if params[:accuracy_min].present?
      scope = scope.where("questions.attempt_count > 0 AND #{accuracy} <= ?", params[:accuracy_max].to_f) if params[:accuracy_max].present?
      scope
    end

    # Every word must appear in the question text, OCR text, tags, source or code.
    def text_search(scope)
      terms = params[:q].to_s.split.first(8)
      terms.each do |term|
        like = "%#{Question.sanitize_sql_like(term)}%"
        scope = scope.where(
          'questions.current_version_id IN (SELECT id FROM question_versions WHERE question_text ILIKE :l OR ocr_text ILIKE :l) ' \
          "OR questions.source ILIKE :l OR questions.code ILIKE :l OR array_to_string(questions.tags, ' ') ILIKE :l OR questions.id = :id",
          l: like, id: term.match?(/\A\d{1,9}\z/) ? term.to_i : 0
        )
      end
      scope
    end
  end
end
