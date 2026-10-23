module ExceptionHandler
  extend ActiveSupport::Concern

  included do
    rescue_from ActiveRecord::RecordNotFound do |e|
      render json: { errors: [e.message] }, status: :not_found
    end

    rescue_from ActiveRecord::RecordInvalid do |e|
      render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
    end

    rescue_from ActiveRecord::RecordNotUnique do
      render json: { errors: ['That record already exists.'] }, status: :conflict
    end

    rescue_from UnprocessableError do |e|
      render json: { errors: e.errors }, status: :unprocessable_entity
    end

    rescue_from ConflictError do |e|
      render json: { errors: [e.message] }, status: :conflict
    end

    rescue_from ExamRuleError do |e|
      render json: { errors: [e.message], code: e.code }, status: :forbidden
    end

    rescue_from ActiveRecord::DeleteRestrictionError do |e|
      render json: { errors: [e.message] }, status: :conflict
    end

    rescue_from NotAuthorizedError do
      render json: { errors: ['Please sign in to continue.'] }, status: :unauthorized
    end

    rescue_from ActionController::ParameterMissing do |e|
      render json: { errors: [e.message] }, status: :unprocessable_entity
    end

    rescue_from CanCan::AccessDenied do
      render json: { errors: ['You are not allowed to do that.'] }, status: :forbidden
    end
  end
end
