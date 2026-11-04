module Questions
  # Copies a question as a new draft: same topic, class, target exams, difficulty, source, year, tags, text, display and option
  # settings, numeric key, solution and reference images. The question image and its text reading (OCR), the options (texts and
  # images) and the correct-option choice are left out: they are the part the person redoes for the new question. The copy is
  # always a draft, never Ready. Returns the new Question.
  class Duplicate < BaseService
    BATCH_TAG = /\Abatch:/

    def initialize(question:, user:)
      super()
      @source = question
      @from = question.current_version
      @user = user
    end

    def call
      Questions::Access.assert_write!(@user, @source.subject_id)
      check_topic!
      question = nil
      ActiveRecord::Base.transaction do
        question = create_question
        version = create_version(question)
        question.update!(current_version: version)
      end
      question.reload
    end

    private

    def check_topic!
      topic = @source.topic
      archived = [topic, topic.chapter, topic.chapter.section, topic.chapter.section.subject].find(&:archived?)
      raise UnprocessableError, "#{archived.name} is archived. Move the question to an active topic first." if archived
    end

    def create_question
      question = Question.create!(topic: @source.topic, nature: @source.nature, answer_type: @source.answer_type, status: 'draft',
                                  created_by: @user, difficulty: @source.difficulty, source: @source.source, year: @source.year,
                                  tags: @source.tags.grep_v(BATCH_TAG), ocr_status: 'unavailable')
      Questions::Taggings.sync(question, target_exam_ids: @source.target_exam_ids, grade_ids: @source.grade_ids)
      question
    end

    def create_version(question)
      version = QuestionVersion.create!(
        question: question, created_by: @user, version_number: 1, change_note: "Duplicate of Q-#{@source.id}",
        display_mode: @from.display_mode, option_mode: @from.option_mode, option_count: @from.option_count,
        question_text: @from.question_text, correct_options: [], numeric_answer: @from.numeric_answer,
        numeric_min: @from.numeric_min, numeric_max: @from.numeric_max, solution_text: @from.solution_text,
        model_answer: @from.model_answer
      )
      version.solution_image.attach(@from.solution_image.blob) if @from.solution_image.attached?
      @from.reference_images.each { |image| version.reference_images.attach(image.blob) }
      version
    end
  end
end
