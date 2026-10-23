module Results
  # What a student may see of an exam's results. `own` = own marks only, `own_rank` = + rank and percentile,
  # `full_list` = + the rank list of assigned students. Nothing is visible before publication.
  class Visibility
    def initialize(exam)
      @exam = exam
    end

    def published? = @exam.results_published?

    def rank? = published? && !@exam.result_visibility_own?

    def comparison? = rank?

    def rank_list? = published? && @exam.result_visibility_full_list?

    def answers? = published? && @exam.show_answers

    def solutions? = published? && @exam.show_solutions
  end
end
