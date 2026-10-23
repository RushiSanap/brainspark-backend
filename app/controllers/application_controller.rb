class ApplicationController < ActionController::API
  include ExceptionHandler
  include Pagy::Backend

  before_action :authenticate_user!

  attr_reader :current_user, :current_session

  def current_ability
    @current_ability ||= Ability.new(current_user)
  end

  protected

  def authenticate_user!
    token = request.headers['Authorization'].to_s.sub(/\ABearer\s+/i, '').presence
    session = AuthSession.authenticate(token)
    raise NotAuthorizedError unless session

    @current_session = session
    @current_user = session.user
    session.touch_seen!(ip: request.remote_ip)
  end

  def require_role!(*roles)
    raise CanCan::AccessDenied unless roles.map(&:to_s).include?(current_user.role)
  end

  def require_staff!
    require_role!(:admin, :teacher)
  end

  def require_admin!
    require_role!(:admin)
  end

  def require_student!
    require_role!(:student)
  end

  # Paginates an ActiveRecord relation and renders { data:, meta: } using the serializer.
  def render_page(relation, serializer, **opts)
    pagy, records = pagy(relation, limit: params[:per_page].presence&.to_i || Pagy::DEFAULT[:limit], page: params[:page].presence&.to_i || 1)
    render json: {
      data: records.map { |r| serializer.new(r, **opts).as_json },
      meta: { page: pagy.page, per_page: pagy.limit, total: pagy.count, pages: pagy.pages }
    }
  end

  def render_data(record, serializer, status: :ok, **opts)
    render json: { data: serializer.new(record, **opts).as_json }, status: status
  end

  def audit!(action, auditable = nil, changeset: {}, metadata: {})
    AuditLog.record!(actor: current_user, action: action, auditable: auditable, changeset: changeset,
                     metadata: metadata, request: request)
  end
end
