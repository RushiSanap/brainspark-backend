module Exams
  # Counts shown on exam rows (computed for a whole page at once).
  #   Exams::Stats.call(exams) -> { exam_id => { parts:, questions:, manual:, random:, locked:, roster_size: } }
  class Stats < BaseService
    def initialize(exams)
      super()
      @exams = exams.to_a
      @ids = @exams.map(&:id)
    end

    def call
      parts = ExamPart.where(exam_id: @ids).group(:exam_id).count
      by_source = ExamQuestion.where(exam_id: @ids).group(:exam_id, :source).count
      locked = ExamQuestion.where(exam_id: @ids, locked: true).group(:exam_id).count
      roster = ExamStudent.where(exam_id: @ids).group(:exam_id).count
      @exams.to_h do |exam|
        manual = by_source.fetch([exam.id, 'manual'], 0)
        random = by_source.fetch([exam.id, 'random'], 0)
        roster_size = exam.draft? ? ResolveRoster.call(exam: exam).size : roster.fetch(exam.id, 0)
        [exam.id, { parts: parts.fetch(exam.id, 0), questions: manual + random, manual: manual, random: random,
                    locked: locked.fetch(exam.id, 0), roster_size: roster_size }]
      end
    end
  end
end
