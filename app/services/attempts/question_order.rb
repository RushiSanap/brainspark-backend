module Attempts
  # Builds the per-attempt question order (and option orders) once, at start. The result is stored on the attempt, so
  # it never changes afterwards. Shuffling is seeded from exam/student/attempt_number: reproducible, but different per
  # student and per retest. Parts always keep their order; questions shuffle only within their part.
  class QuestionOrder < BaseService
    def initialize(exam:, student:, attempt_number:) # rubocop:disable Lint/MissingSuper
      @exam = exam
      @student = student
      @attempt_number = attempt_number
    end

    def call
      rng = Random.new(Digest::SHA256.hexdigest("#{@exam.id}:#{@student.id}:#{@attempt_number}").to_i(16))
      by_part = questions.group_by(&:exam_part_id)
      order = @exam.parts.flat_map do |part|
        list = by_part.fetch(part.id, [])
        @exam.shuffle_questions ? list.shuffle(random: rng) : list
      end
      [order.map(&:id), option_orders(order, rng)]
    end

    private

    def questions
      @questions ||= @exam.exam_questions.includes(:question_version).to_a
    end

    def option_orders(order, rng)
      return {} unless @exam.shuffle_options

      order.each_with_object({}) do |eq, memo|
        version = eq.question_version
        next unless version.option_mode == 'separate'

        memo[eq.id.to_s] = version.option_labels.shuffle(random: rng)
      end
    end
  end
end
