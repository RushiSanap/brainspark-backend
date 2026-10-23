module Api
  module V1
    # Result publishing for staff (admin: any exam, teacher: own exams). Students never call these.
    class ResultsPublishingController < ApplicationController
      before_action :require_staff!
      before_action :load_exam

      # POST /exams/:exam_id/results/publish
      def publish
        outcome = Results::Publish.call(exam: @exam)
        audit!('results.publish', @exam, metadata: { notified: outcome.notified, already_published: outcome.already_published })
        render json: { data: payload(outcome.exam).merge(already_published: outcome.already_published, notified: outcome.notified) }
      end

      # POST /exams/:exam_id/results/unpublish
      def unpublish
        Results::Unpublish.call(exam: @exam)
        audit!('results.unpublish', @exam)
        render json: { data: payload(@exam) }
      end

      # POST /exams/:exam_id/results/reevaluate
      def reevaluate
        count = Evaluation::ReevaluateExam.call(exam: @exam)
        audit!('results.reevaluate', @exam, metadata: { evaluated: count })
        render json: { data: payload(@exam).merge(evaluated: count) }
      end

      private

      def load_exam
        @exam = Exam.find(params.expect(:exam_id))
        raise CanCan::AccessDenied unless current_user.admin? || (current_user.teacher? && @exam.creator_id == current_user.id)
      end

      def payload(exam)
        exam.reload
        { exam_id: exam.id, results_published: exam.results_published?, results_published_at: exam.results_published_at&.iso8601,
          result_publish_mode: exam.result_publish_mode, results_count: exam.results.count,
          pending_attempts: exam.attempts.open_attempts.count }
      end
    end
  end
end
