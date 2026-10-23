module Exams
  # POST /exam_templates { exam_id, name } - saves the pattern of an exam (not its questions, schedule or assignments).
  class SaveTemplate < BaseService
    def initialize(user:, exam:, name:)
      super()
      @user = user
      @exam = exam
      @name = name
    end

    def call
      Access.new(@user).authorize!(@exam)
      ExamTemplate.create!(name: @name, creator: @user, config: TemplateConfig.from_exam(@exam))
    end
  end
end
