module Api
  module V1
    class GradesController < ApplicationController
      # GET /api/v1/grades  (any signed-in role)
      def index
        render json: { data: GradeSerializer.collection(Grade.all) }
      end
    end
  end
end
