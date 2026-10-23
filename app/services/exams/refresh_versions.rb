module Exams
  # Points every exam question at its question's current version. Drafts follow edits made in the bank; publishing runs
  # this one last time and the paper is frozen from then on.
  class RefreshVersions < BaseService
    def initialize(exam:)
      super()
      @exam = exam
    end

    def call
      @exam.exam_questions.includes(:question).find_each do |eq|
        current = eq.question.current_version_id
        eq.update_columns(question_version_id: current) if current && current != eq.question_version_id # rubocop:disable Rails/SkipsModelValidations
      end
    end
  end
end
