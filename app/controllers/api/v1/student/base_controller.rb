module Api
  module V1
    module Student
      # Everything under /api/v1/student is for students only. Attempts are always looked up through the current
      # student, so another student's attempt or result is simply "not found".
      class BaseController < ApplicationController
        before_action :require_student!

        protected

        def request_info
          { ip: request.remote_ip, user_agent: request.user_agent.to_s.first(255) }
        end

        # Loads the student's own attempt and applies the lazy timer rules (heartbeat loss, time up, hard end).
        def load_attempt(id = params[:id])
          attempt = Attempt.where(student_id: current_user.id).includes(:exam).find(id)
          Attempts::Refresh.call(attempt: attempt, **request_info)
          attach_session(attempt)
          attempt
        end

        # One session per student: the attempt follows the newest login.
        def attach_session(attempt)
          return unless attempt.open? && current_session && attempt.auth_session_id != current_session.id

          previous = attempt.auth_session_id
          attempt.update_columns(auth_session_id: current_session.id) # rubocop:disable Rails/SkipsModelValidations
          return unless previous

          attempt.events.create!(kind: 'session_replaced', ip_address: request.remote_ip, user_agent: request.user_agent.to_s.first(255),
                                 data: { previous_session_id: previous })
        end

        def render_state(attempt, status: :ok, **extra)
          render json: { data: AttemptStateSerializer.new(attempt, now: Time.current).as_json.merge(extra) }, status: status
        end
      end
    end
  end
end
