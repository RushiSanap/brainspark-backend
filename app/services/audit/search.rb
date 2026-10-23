module Audit
  # Filtered audit log query (newest first). params: actor_id, action (prefix match, e.g. "users." or "users.create"),
  # auditable_type, auditable_id, from, to (dates or times; `to` as a plain date includes the whole day), q (free text).
  class Search < BaseService
    def initialize(params:)
      super()
      @params = params
    end

    def call # rubocop:disable Metrics/CyclomaticComplexity
      rel = AuditLog.includes(:actor)
      rel = rel.where(actor_id: @params[:actor_id]) if @params[:actor_id].present?
      rel = rel.where('audit_logs.action ILIKE ?', "#{like(@params[:action])}%") if @params[:action].present?
      rel = rel.where(auditable_type: @params[:auditable_type]) if @params[:auditable_type].present?
      rel = rel.where(auditable_id: @params[:auditable_id]) if @params[:auditable_id].present?
      rel = rel.where(created_at: parse(@params[:from])..) if @params[:from].present?
      rel = rel.where(created_at: ..parse(@params[:to], end_of_day: true)) if @params[:to].present?
      rel = text(rel) if @params[:q].present?
      rel.order(created_at: :desc, id: :desc)
    end

    private

    def like(value)
      ActiveRecord::Base.sanitize_sql_like(value.to_s.strip)
    end

    def text(rel)
      term = "%#{like(@params[:q])}%"
      rel.left_joins(:actor).where(
        'audit_logs.action ILIKE :t OR audit_logs.auditable_type ILIKE :t OR users.name ILIKE :t OR users.username ILIKE :t ' \
        'OR audit_logs.metadata::text ILIKE :t OR audit_logs.changeset::text ILIKE :t', t: term
      )
    end

    def parse(value, end_of_day: false)
      text = value.to_s.strip
      time = Time.zone.parse(text) || raise(ArgumentError)
      date_only = text.match?(/\A\d{4}-\d{2}-\d{2}\z/)
      date_only && end_of_day ? time.end_of_day : time
    rescue ArgumentError
      raise UnprocessableError, "'#{text}' is not a valid date."
    end
  end
end
