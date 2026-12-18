module Results
  # Re-evaluates every finished attempt now (ranks included). On a published exam the students whose score changed are
  # told (kind result_updated, parents included). Before publishing nobody is told: no one has seen a result yet.
  #   Results::Reevaluate.call(exam:) -> Outcome(exam, evaluated, changed, notified)
  class Reevaluate < BaseService
    KIND = 'result_updated'.freeze

    Outcome = Struct.new(:exam, :evaluated, :changed, :notified, keyword_init: true)

    def initialize(exam:) # rubocop:disable Lint/MissingSuper
      @exam = exam
    end

    def call
      before = scores
      evaluated = Evaluation::ReevaluateExam.call(exam: @exam)
      changed = @exam.results_published? ? scores.reject { |student_id, score| before[student_id] == score }.keys : []
      Outcome.new(exam: @exam, evaluated: evaluated, changed: changed.size, notified: notify(changed))
    end

    private

    def scores
      @exam.results.pluck(:student_id, :score).to_h
    end

    def notify(student_ids)
      return 0 if student_ids.empty?

      Notifications::Broadcast.call(users: User.where(id: student_ids), kind: KIND, title: "Result updated: #{@exam.title}",
                                    body: "Your result for #{@exam.title} has been updated.", data: { exam_id: @exam.id },
                                    parents: true).to_i
    end
  end
end
