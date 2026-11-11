module Exams
  # The class and scope an exam's Details step sets, and the rules between them and the category:
  #   full mock, custom                              one or more classes, no scope
  #   subject / section / chapter / topic test       exactly one class, then the subject, then (by category) the section, chapter, topic
  # Levels below the category's depth are cleared. The chosen nodes must belong together: the subject taught in the class, the section in
  # that subject and class, the chapter in the section, the topic in the chapter, none archived.
  # An exam with neither class nor scope (older exams, or an API client that sends neither) is left as it is.
  # Questions that fall outside a changed class or scope are refused (409) unless remove_outside is true, which removes them.
  class ScopeRules < BaseService
    # [name, exam column, model, the column linking it to its parent, the exam column of that parent]
    LEVELS = [
      ['subject', :scope_subject_id, Subject, nil, nil],
      ['section', :scope_section_id, Section, :subject_id, :scope_subject_id],
      ['chapter', :scope_chapter_id, Chapter, :section_id, :scope_section_id],
      ['topic', :scope_topic_id, Topic, :chapter_id, :scope_chapter_id]
    ].freeze

    # grade_ids: the classes sent with the request, or nil when none were sent (the exam keeps the ones it has)
    def initialize(exam:, grade_ids:, remove_outside: false)
      super()
      @exam = exam
      @sent_grades = grade_ids.nil? ? nil : Array(grade_ids).map(&:to_i).uniq
      @remove_outside = remove_outside
    end

    def call
      grades = @sent_grades || @exam.grade_ids
      depth = Attributes::SCOPE_DEPTH[@exam.category]
      clear_below(depth)
      return @exam unless grades.any? || @exam.scope_subject_id

      check_phase!(grades)
      errors = problems(grades, depth)
      raise UnprocessableError, errors if errors.any?

      apply(grades)
    end

    private

    def apply(grades)
      @exam.grade_ids = grades unless @sent_grades.nil?
      drop_outside_questions if @exam.draft? && @exam.persisted?
      @exam
    end

    def clear_below(depth)
      LEVELS.each_with_index { |(_name, key), index| @exam[key] = nil if depth.nil? || index >= depth }
    end

    def check_phase!(grades)
      return unless @sent_grades && !@exam.draft? && grades.sort != @exam.grade_ids.sort

      raise UnprocessableError, 'Classes cannot change once the exam is published.'
    end

    def problems(grades, depth)
      errors = []
      errors << 'Choose a class.' if grades.empty?
      errors << 'Some of the classes do not exist.' if grades.any? && Grade.where(id: grades).count != grades.size
      return errors unless depth

      errors << 'Choose exactly one class for this kind of test.' if grades.size > 1
      errors + level_problems(grades.first, depth)
    end

    def level_problems(grade_id, depth)
      levels = LEVELS.first(depth)
      missing = levels.filter_map { |name, key| "Choose the #{name}." unless @exam[key] }
      return missing if missing.any? || grade_id.nil?

      nodes = levels.map { |_name, key, model| model.unscoped.find_by(id: @exam[key]) }
      linked = chain_problem(levels, nodes)
      linked ? [linked] : node_problems(nodes, grade_id)
    end

    # The first node that does not exist or does not sit under the one above it.
    def chain_problem(levels, nodes)
      levels.each_with_index do |(name, _key, _model, parent, parent_key), index|
        return "That #{name} does not exist." unless nodes[index]
        return "That #{name} is not in this #{levels[index - 1][0]}." if parent && nodes[index][parent] != @exam[parent_key]
      end
      nil
    end

    def node_problems(nodes, grade_id)
      subject, section = nodes
      return ["#{subject.name} is not taught in that class."] unless SubjectGrade.exists?(subject_id: subject.id, grade_id: grade_id)
      return ['That section is not in this subject and class.'] if section && section.grade_id != grade_id

      archived = nodes.find(&:archived?)
      archived ? ["#{archived.name} is archived. Choose an active one."] : []
    end

    # Questions already chosen that no longer belong: asks first, unless told to remove them.
    def drop_outside_questions
      return unless @sent_grades || @exam.changed.map(&:to_sym).intersect?(LEVELS.pluck(1))

      outside = @exam.exam_questions.where.not(question_id: @exam.restrict_to_scope(Question.all).select(:id))
      count = outside.count
      return if count.zero?

      raise ConflictError, outside_message(count) unless @remove_outside

      outside.destroy_all
      Reposition.call(exam: @exam)
    end

    def outside_message(count)
      "#{count} #{'question'.pluralize(count)} in this exam #{count == 1 ? 'is' : 'are'} outside the new class or scope. " \
        'Confirm to remove them.'
    end
  end
end
