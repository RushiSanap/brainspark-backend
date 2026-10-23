module Api
  module V1
    # Staff actions on one student of a running exam. Teachers may only act on students of their batches.
    class MonitoringActionsController < AnalyticsBaseController
      before_action :load_exam!
      before_action :load_student!

      # POST /api/v1/exams/:exam_id/students/:student_id/grant_time { minutes, allow_past_hard_end }
      def grant_time
        outcome = Monitoring::GrantTime.call(exam: @exam, student_id: @student_id, minutes: params.require(:minutes),
                                             allow_past_hard_end: params[:allow_past_hard_end])
        audit!('monitoring.grant_time', outcome.exam_student,
               changeset: { minutes: outcome.minutes, applied_seconds: outcome.applied_seconds, mode: outcome.mode },
               metadata: { exam_id: @exam.id, student_id: @student_id, allow_past_hard_end: params[:allow_past_hard_end] })
        render json: { data: { mode: outcome.mode, minutes: outcome.minutes, applied_seconds: outcome.applied_seconds,
                               capped: outcome.capped, student: board_row } }
      end

      # POST /api/v1/exams/:exam_id/students/:student_id/force_submit
      def force_submit
        attempt = Monitoring::ForceSubmit.call(exam: @exam, student_id: @student_id)
        audit!('monitoring.force_submit', attempt, changeset: { status: attempt.status },
                                                   metadata: { exam_id: @exam.id, student_id: @student_id })
        render json: { data: { attempt_id: attempt.id, status: attempt.status, student: board_row } }
      end

      # POST /api/v1/exams/:exam_id/students/:student_id/allow_reentry
      def allow_reentry
        outcome = Monitoring::AllowReentry.call(exam: @exam, student_id: @student_id)
        audit!('monitoring.allow_reentry', outcome.attempt,
               changeset: { revoked_sessions: outcome.revoked_sessions, resumed: outcome.resumed },
               metadata: { exam_id: @exam.id, student_id: @student_id })
        render json: { data: { revoked_sessions: outcome.revoked_sessions, resumed: outcome.resumed, student: board_row } }
      end

      # POST /api/v1/exams/:exam_id/students/:student_id/retest { window_start_at, hard_login_at, hard_end_at }
      def retest
        outcome = Monitoring::GrantRetest.call(exam: @exam, student_id: @student_id, window_start_at: params[:window_start_at],
                                               hard_login_at: params[:hard_login_at], hard_end_at: params[:hard_end_at])
        roster = outcome.exam_student
        audit!('monitoring.retest', roster, changeset: { mode: outcome.mode, retest_attempt_number: outcome.attempt_number,
                                                         window_start_at: params[:window_start_at], hard_login_at: params[:hard_login_at],
                                                         hard_end_at: params[:hard_end_at] },
                                            metadata: { exam_id: @exam.id, student_id: @student_id })
        render json: { data: { mode: outcome.mode, attempt_number: outcome.attempt_number,
                               window_start_at: roster.window_start_override_at.iso8601,
                               hard_login_at: roster.hard_login_override_at.iso8601,
                               hard_end_at: roster.hard_end_override_at.iso8601, student: board_row } }
      end

      private

      def load_student!
        @student_id = params[:student_id].to_i
        raise CanCan::AccessDenied unless access.student_allowed?(@student_id)
      end

      def board_row
        Monitoring::Board.call(exam: @exam, batch_ids: people_batch_ids, student_id: @student_id)[:students].first
      end
    end
  end
end
