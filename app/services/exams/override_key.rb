module Exams
  # PUT /exams/:id/questions/:id/key - fix the answer key for THIS exam (stored as exam_questions.key_override).
  #   correct_options: ["B"]                      (single / multiple)
  #   numeric_answer / numeric_min / numeric_max  (numerical)
  # With also_update_question=true a new QuestionVersion carrying the corrected key is created and becomes the question's
  # current version (other exams keep the version they froze). Without it the bank is untouched.
  class OverrideKey < BaseService
    COPIED = %i[display_mode option_mode option_count question_text ocr_text solution_text model_answer].freeze

    def initialize(exam:, user:, exam_question_id:, key:, also_update_question: false)
      super()
      @exam = exam
      @user = user
      @access = Access.new(user)
      @id = exam_question_id
      @key = key.to_h.symbolize_keys
      @also = ActiveModel::Type::Boolean.new.cast(also_update_question)
    end

    def call
      @access.authorize!(@exam)
      Guard.draft!(@exam, 'Answer keys')
      Exam.transaction do
        eq = @exam.exam_questions.includes(question: :current_version).find(@id)
        version = eq.question.current_version || eq.question_version
        override = build_override(eq.question, version)
        eq.update!(key_override: override)
        create_version!(eq, version, override) if @also
        eq
      end
    end

    private

    def build_override(question, version)
      if question.answer_type_numerical?
        numeric_override
      else
        options = Array(@key[:correct_options]).map { |o| o.to_s.upcase }.uniq
        raise UnprocessableError, 'Give the correct option(s).' if options.empty?

        too_many = question.answer_type_single? && options.size != 1
        raise UnprocessableError, 'A single-correct question has exactly one correct option.' if too_many

        unknown = options - version.option_labels
        raise UnprocessableError, "Options must be among #{version.option_labels.join(', ')}." if unknown.any?

        { correct_options: options.sort }
      end
    end

    def numeric_override # rubocop:disable Metrics/CyclomaticComplexity
      values = %i[numeric_answer numeric_min numeric_max].index_with { |k| @key[k].presence && Float(@key[k].to_s) }
      no_range = values[:numeric_min].nil? || values[:numeric_max].nil?
      raise UnprocessableError, 'Give the numeric answer, or both a minimum and a maximum.' if values[:numeric_answer].nil? && no_range
      raise UnprocessableError, 'The minimum cannot be above the maximum.' if !no_range && values[:numeric_min] > values[:numeric_max]

      values
    rescue ArgumentError
      raise UnprocessableError, 'Numeric values must be numbers.'
    end

    def create_version!(exam_question, version, override)
      question = exam_question.question
      next_number = question.versions.maximum(:version_number).to_i + 1
      copy = QuestionVersion.new(version.slice(*COPIED).merge(question: question, version_number: next_number,
                                                              created_by: @user, change_note: "Answer key fixed from exam ##{@exam.id}"))
      copy.correct_options = override[:correct_options] || []
      copy.assign_attributes(override.slice(:numeric_answer, :numeric_min, :numeric_max)) if question.answer_type_numerical?
      copy.save!
      copy_attachments(version, copy)
      question.update!(current_version: copy)
      exam_question.update!(question_version: copy)
    end

    def copy_attachments(from, to)
      %i[question_image original_image solution_image].each do |name|
        to.public_send(name).attach(from.public_send(name).blob) if from.public_send(name).attached?
      end
      from.reference_images.each { |img| to.reference_images.attach(img.blob) }
      from.options.each do |opt|
        copy = to.options.create!(label: opt.label, body_text: opt.body_text, position: opt.position)
        copy.image.attach(opt.image.blob) if opt.image.attached?
      end
    end
  end
end
