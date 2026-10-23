module Api
  module V1
    module Student
      class ExamsController < BaseController
        # GET /student/exams
        def index
          now = Time.current
          groups = ::Student::ExamsOverview.call(student: current_user, now: now)
          data = groups.transform_values do |entries|
            entries.map do |e|
              StudentExamSerializer.new(e.exam, exam_student: e.exam_student, attempt: e.attempt, result: e.result, now: now).as_json
            end
          end
          render json: { data: data.merge(server_now: now.iso8601) }
        end

        # GET /student/exams/:id  (instructions page)
        def show
          exam = Exam.where(status: %w[published cancelled]).find(params.expect(:id))
          roster = ExamStudent.find_by(exam_id: exam.id, student_id: current_user.id)
          raise ActiveRecord::RecordNotFound, 'Exam not found' unless roster || exam.is_demo

          attempt = Attempt.where(exam_id: exam.id, student_id: current_user.id).order(:attempt_number).last
          render_data(exam, StudentExamSerializer, exam_student: roster, attempt: attempt, detail: true, now: Time.current)
        end

        # POST /student/exams/:id/start  { accepted_instructions: true }
        def start
          exam = Exam.find(params.expect(:id))
          outcome = Attempts::Start.call(student: current_user, exam: exam, accepted_instructions: params[:accepted_instructions],
                                         auth_session: current_session, **request_info)
          render json: { data: AttemptSerializer.new(outcome.attempt, now: Time.current, resumed: outcome.resumed).as_json },
                 status: outcome.resumed ? :ok : :created
        end
      end
    end
  end
end
