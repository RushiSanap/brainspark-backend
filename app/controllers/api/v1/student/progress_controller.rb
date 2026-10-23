module Api
  module V1
    module Student
      class ProgressController < BaseController
        # GET /student/progress
        def show
          render json: { data: ::Student::Progress.call(student: current_user) }
        end
      end
    end
  end
end
