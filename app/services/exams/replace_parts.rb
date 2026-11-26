module Exams
  # PUT /exams/:id/parts { parts: [{ id?, name, subject_id, question_count, duration_minutes, position,
  #   marks_per_question?, negative_marks? }] }
  # Replaces the part list. Parts are matched by id, then by name, so their questions stay attached; a part that is left out
  # must be empty. The exam total_questions becomes the sum of the part counts (total marks follow while they were consistent).
  class ReplaceParts < BaseService
    FIELDS = %i[name subject_id question_count duration_minutes shares_timer marks_per_question negative_marks].freeze

    def initialize(exam:, user:, parts:)
      super()
      @exam = exam
      @access = Access.new(user)
      @parts = Array(parts).map { |p| (p.respond_to?(:to_unsafe_h) ? p.to_unsafe_h : p.to_h).with_indifferent_access }
    end

    def call
      @access.authorize!(@exam)
      Guard.draft!(@exam, 'Parts')
      validate!
      Exam.transaction do
        @exam.lock!
        was_consistent = Marking.consistent?(@exam)
        kept = save_parts
        remove_others(kept)
        update_totals(was_consistent)
        Reposition.call(exam: @exam.reload)
      end
      @exam.parts.reload
    end

    private

    def validate! # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/AbcSize
      raise UnprocessableError, 'An exam needs at least one part.' if @parts.empty?
      if Attributes::SINGLE_SUBJECT_CATEGORIES.include?(@exam.category) && @parts.size != 1
        raise UnprocessableError,
              'A single-subject exam has exactly one part.'
      end
      raise UnprocessableError, 'Every part needs a name.' if @parts.any? { |p| p[:name].blank? }
      raise UnprocessableError, 'The first part has no part above it to share a timer with.' if shares?(@parts.first)

      subject_ids = @parts.filter_map { |p| p[:subject_id].presence&.to_i }
      raise UnprocessableError, 'Unknown subject.' if Subject.unscoped.where(id: subject_ids).count != subject_ids.uniq.size

      @access.assert_subjects!(subject_ids)
      negatives = @parts.any? do |p|
        %i[question_count duration_minutes marks_per_question negative_marks].any? do |f| # rubocop:disable Performance/CollectionLiteralInLoop
          p[f].present? && p[f].to_f.negative?
        end
      end
      raise UnprocessableError, 'Counts, durations and marks must not be negative.' if negatives
    end

    def save_parts
      existing = @exam.parts.to_a
      @parts.each_with_index.map do |attrs, i|
        part = match(existing, attrs) || @exam.parts.build
        existing.delete(part)
        part.assign_attributes(assignable(attrs).merge(position: attrs[:position].presence&.to_i || i))
        part.save!
        part
      end
    end

    def shares?(attrs)
      ActiveModel::Type::Boolean.new.cast(attrs[:shares_timer]) || false
    end

    def match(existing, attrs)
      existing.find { |p| attrs[:id].present? && p.id == attrs[:id].to_i } ||
        existing.find { |p| attrs[:id].blank? && p.name.casecmp?(attrs[:name].to_s.strip) }
    end

    def assignable(attrs)
      data = attrs.slice(*FIELDS)
      data[:name] = data[:name].to_s.strip
      data[:subject_id] = data[:subject_id].presence&.to_i
      data[:question_count] = data[:question_count].to_i
      data[:duration_minutes] = data[:duration_minutes].presence&.to_i
      data[:shares_timer] = shares?(data)
      # a part sharing its timer keeps no duration of its own: the block's first part carries the time
      data[:duration_minutes] = nil if data[:shares_timer]
      data[:marks_per_question] = data[:marks_per_question].presence&.to_d
      data[:negative_marks] = data[:negative_marks].presence&.to_d
      data
    end

    def remove_others(kept)
      @exam.parts.reload.each do |part|
        next if kept.include?(part)
        raise UnprocessableError, "Part #{part.name} still has questions. Remove them first." if part.exam_questions.exists?

        part.destroy!
      end
      @exam.parts.reload
    end

    def update_totals(was_consistent)
      sum = @exam.parts.sum(&:question_count)
      if sum.positive?
        @exam.total_questions = sum
        @exam.total_marks = Marking.expected_total(@exam) if was_consistent
        @exam.save!
      end
      Marking.reapply!(@exam)
    end
  end
end
