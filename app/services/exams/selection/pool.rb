module Exams
  module Selection
    # Loads the candidate questions for one selection spec: ready objective questions inside the scope that pass every
    # filter, minus anything already used in the exam.
    class Pool
      SCOPE_COLUMNS = { 'subject' => :subject_id, 'section' => :section_id, 'chapter' => :chapter_id, 'topic' => :topic_id }.freeze

      # exclude_ids: question ids that must not be picked (everything already in the exam, picks made earlier in this run)
      def initialize(exam:, spec:, subject_id: nil, allowed_subject_ids: nil, exclude_ids: [])
        @exam = exam
        @spec = spec
        @subject_id = subject_id
        @allowed_subject_ids = allowed_subject_ids
        @exclude_ids = exclude_ids
      end

      def candidates
        Candidate.from_scope(relation)
      end

      def relation
        filters = @spec[:filters]
        rel = Question.usable_in_exams.where.not(current_version_id: nil)
        rel = rel.where(SCOPE_COLUMNS.fetch(@spec[:scope][:level]) => @spec[:scope][:ids])
        rel = @exam.restrict_to_scope(rel)
        rel = rel.where(subject_id: @subject_id) if @subject_id
        rel = rel.where(subject_id: @allowed_subject_ids) if @allowed_subject_ids
        excluded = (@exclude_ids + filters[:exclude_question_ids] + recently_used_ids(filters[:exclude_recently_used])).uniq
        rel = rel.where.not(id: excluded) if excluded.any?
        apply_filters(rel, filters)
      end

      private

      def apply_filters(rel, filters)
        if filters[:target_exam_ids].any?
          rel = rel.where(id: QuestionTargetExam.where(target_exam_id: filters[:target_exam_ids]).select(:question_id))
        end
        rel = rel.where(source: filters[:sources]) if filters[:sources].any?
        rel = rel.where('questions.tags && ARRAY[?]::text[]', filters[:tags]) if filters[:tags].any?
        rel = rel.where.not('questions.tags && ARRAY[?]::text[]', filters[:exclude_tags]) if filters[:exclude_tags].any?
        rel = restrict_to_grades(rel, filters[:grade_ids]) if filters[:grade_ids].any?
        rel
      end

      # A question matches a class when it is tagged with it, or (untagged) its section belongs to that class.
      def restrict_to_grades(rel, grade_ids)
        tagged = QuestionGrade.where(grade_id: grade_ids).select(:question_id)
        in_class = Section.unscoped.where(grade_id: grade_ids).select(:id)
        untagged = Question.where.not(id: QuestionGrade.select(:question_id)).where(section_id: in_class)
        rel.where(id: tagged).or(rel.where(id: untagged.select(:id)))
      end

      # Questions used by recent exams of the same batches ("skip what these students saw in the last N days / N exams").
      def recently_used_ids(config)
        return [] if config.blank?

        exams = Exam.where(status: 'published').where.not(id: @exam.id)
        batch_ids = config[:batch_ids].presence || @exam.assignments.where(assignable_type: 'Batch').pluck(:assignable_id)
        if batch_ids.any?
          roster = ExamStudent.joins(student: :student_profile).where(student_profiles: { batch_id: batch_ids })
          exams = exams.where(id: roster.select(:exam_id))
        end
        exams = exams.where('COALESCE(exams.window_start_at, exams.published_at) >= ?', config[:days].days.ago) if config[:days]
        exams = exams.reorder(Arel.sql('COALESCE(exams.window_start_at, exams.published_at) DESC')).limit(config[:exams]) if config[:exams]
        ExamQuestion.where(exam_id: exams.select(:id)).distinct.pluck(:question_id)
      end
    end
  end
end
