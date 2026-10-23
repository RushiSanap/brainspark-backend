module Api
  module V1
    module Student
      class AttemptsController < BaseController
        # GET /student/attempts/:id[?question_ids=1,2]
        def show
          attempt = load_attempt
          Attempts::Heartbeat.touch(attempt, Time.current) # rubocop:disable Rails/SkipsModelValidations
          ids = params[:question_ids].to_s.split(',').map(&:to_i).presence
          render_data(attempt, AttemptSerializer, now: Time.current, question_ids: ids)
        end

        # POST /student/attempts/:id/heartbeat
        def heartbeat
          attempt = Attempts::Heartbeat.call(attempt: scoped_attempt, **request_info)
          render_state(attempt)
        end

        # POST /student/attempts/:id/pause   (pause mode only; no-op otherwise)
        def pause
          attempt = load_attempt
          before = attempt.status
          Attempts::Pause.call(attempt: attempt, reason: 'explicit', **request_info) if attempt.in_progress?
          render_state(attempt, pause_applied: before != 'paused' && attempt.paused?)
        end

        # POST /student/attempts/:id/resume
        def resume
          attempt = scoped_attempt
          info = Attempts::Resume.call(attempt: attempt, auth_session: current_session, **request_info)
          attempt = info.attempt
          render json: { data: AttemptSerializer.new(attempt, now: Time.current, resume: info).as_json }
        end

        # POST /student/attempts/:id/events  { kind:, data: {} }
        def events
          outcome = Attempts::RecordEvent.call(attempt: scoped_attempt, kind: params.require(:kind), data: params[:data] || {},
                                               **request_info)
          render_state(outcome.attempt, recorded: outcome.recorded, counted: outcome.counted, violation_count: outcome.violation_count,
                                        violation_limit: outcome.limit, auto_submitted: outcome.auto_submitted)
        end

        # POST /student/attempts/:id/submit
        def submit
          attempt = Attempts::Submit.call(attempt: scoped_attempt, **request_info)
          render_state(attempt)
        end

        protected

        # navigator.sendBeacon cannot set headers: for #pause the token may travel in the (text/plain) body or ?token=.
        def authenticate_user!
          adopt_beacon_token if action_name == 'pause' && request.headers['Authorization'].blank?
          super
        end

        private

        def scoped_attempt
          Attempt.where(student_id: current_user.id).includes(:exam).find(params.expect(:id)).tap { |a| attach_session(a) }
        end

        def adopt_beacon_token
          token = params[:token].presence || token_from_body
          request.headers['Authorization'] = "Bearer #{token}" if token
        end

        def token_from_body
          body = request.raw_post.to_s.strip
          return nil if body.empty?

          parsed = JSON.parse(body)
          parsed.is_a?(Hash) ? parsed['token'] : nil
        rescue JSON::ParserError
          body[/\Atoken=(.+)\z/, 1] || (body.match?(/\s/) ? nil : body)
        end
      end
    end
  end
end
