module Api
  module V1
    module Student
      class ResponsesController < BaseController
        # PUT /student/attempts/:attempt_id/responses/:exam_question_id
        # The body is read from request_parameters: the route's own `action` param would shadow a body field named `action`.
        def update
          attempt = own_attempt
          item = body_item(request.request_parameters).merge(exam_question_id: params[:exam_question_id])
          entry = Attempts::RecordResponse.call(attempt: attempt, items: [item], batch: false, **request_info).first
          render json: { data: { applied: entry.applied,
                                 response: AttemptSerializer.response_json(entry.response) }.merge(clock_payload(attempt)) }
        end

        # PUT /student/attempts/:attempt_id/responses  { items: [ {exam_question_id, action, ...} ] }  (offline queue flush)
        def batch
          attempt = own_attempt
          raw = request.request_parameters[:items]
          raise UnprocessableError, 'items must be a non-empty list' unless raw.is_a?(Array) && raw.any?
          raise UnprocessableError, 'at most 200 items per request' if raw.size > 200

          items = raw.map { |i| i.is_a?(Hash) ? body_item(i).merge(exam_question_id: i[:exam_question_id]) : {} }
          entries = Attempts::RecordResponse.call(attempt: attempt, items: items, batch: true, **request_info)
          render json: { data: { results: entries.map { |e| entry_json(e) } }.merge(clock_payload(attempt)) }
        end

        private

        def own_attempt
          Attempt.where(student_id: current_user.id).includes(:exam).find(params.expect(:attempt_id))
        end

        def body_item(source)
          source.with_indifferent_access.slice(:action, :selected_options, :numeric_value, :time_spent_seconds, :client_seq).symbolize_keys
        end

        def entry_json(entry)
          if entry.error
            return { exam_question_id: entry.exam_question_id, client_seq: entry.client_seq, applied: false,
                     error: entry.error }
          end

          { exam_question_id: entry.exam_question_id, client_seq: entry.client_seq, applied: entry.applied,
            response: AttemptSerializer.response_json(entry.response) }
        end

        def clock_payload(attempt)
          state = AttemptStateSerializer.new(attempt.reload, now: Time.current).as_json
          state.slice(:remaining_seconds, :server_now, :status, :current_exam_question_id, :parts).merge(attempt_status: state[:status])
        end
      end
    end
  end
end
