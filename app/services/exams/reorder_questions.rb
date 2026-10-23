module Exams
  # PATCH /exams/:id/questions/reorder { ids: [exam_question_id...], moves: [{ id:, part_id: }] }
  # `ids` is the wanted global order (ids left out keep their relative order at the end). The paper is always grouped by
  # part (parts in part order). `moves` optionally moves a question to another part.
  class ReorderQuestions < BaseService
    def initialize(exam:, user:, ids:, moves: [])
      super()
      @exam = exam
      @access = Access.new(user)
      @ids = Array(ids).map(&:to_i)
      @moves = Array(moves)
    end

    def call
      @access.authorize!(@exam)
      Guard.draft!(@exam)
      Exam.transaction do
        @exam.lock!
        all = @exam.exam_questions.to_a
        unknown = @ids - all.map(&:id)
        raise UnprocessableError, "Unknown exam question ids: #{unknown.join(', ')}" if unknown.any?

        apply_moves(all)
        rank = @ids.each_with_index.to_h
        rest = all.reject { |eq| rank.key?(eq.id) }.map(&:id)
        rest.each_with_index { |id, i| rank[id] = @ids.size + i }
        all.each { |eq| eq.update_columns(position: rank.fetch(eq.id) + 1) } # rubocop:disable Rails/SkipsModelValidations
        Reposition.call(exam: @exam.reload)
      end
      @exam.exam_questions.reload
    end

    private

    def apply_moves(all)
      by_id = all.index_by(&:id)
      @moves.each do |move|
        move = move.respond_to?(:to_unsafe_h) ? move.to_unsafe_h : move.to_h
        move = move.with_indifferent_access
        eq = by_id[move[:id].to_i] or raise UnprocessableError, "Unknown exam question #{move[:id]}"
        part = @exam.parts.find(move[:part_id])
        eq.update_columns(exam_part_id: part.id) # rubocop:disable Rails/SkipsModelValidations
      end
    end
  end
end
