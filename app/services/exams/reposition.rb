module Exams
  # Renumbers exam_questions.position 1..N grouped by part (part order first) and keeps selection_mode in step
  # with how the paper was built (manual / random / hybrid).
  class Reposition < BaseService
    def initialize(exam:)
      super()
      @exam = exam
    end

    def call
      order = @exam.parts.each_with_index.to_h { |p, i| [p.id, i] }
      rows = ExamQuestion.where(exam_id: @exam.id).pluck(:id, :exam_part_id, :position)
      sorted = rows.sort_by { |id, part_id, pos| [order[part_id] || 0, pos, id] }
      sorted.each_with_index do |(id, _part_id, pos), index|
        ExamQuestion.where(id: id).update_all(position: index + 1) if pos != index + 1 # rubocop:disable Rails/SkipsModelValidations
      end
      sync_selection_mode
    end

    private

    def sync_selection_mode
      sources = ExamQuestion.where(exam_id: @exam.id).distinct.pluck(:source)
      mode = if sources.include?('random') && sources.include?('manual') then 'hybrid'
             elsif sources.include?('random') then 'random'
             else 'manual'
             end
      @exam.update_columns(selection_mode: mode) if sources.any? && @exam.selection_mode != mode # rubocop:disable Rails/SkipsModelValidations
    end
  end
end
