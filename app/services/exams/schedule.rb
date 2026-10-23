module Exams
  # Parsing and defaulting of the schedule fields (window_start_at, window_end_at, hard_login_at, hard_end_at).
  module Schedule
    FIELDS = %i[window_start_at window_end_at hard_login_at hard_end_at].freeze
    BUFFER = 15.minutes
    LOGIN_GRACE = 30.minutes

    module_function

    # Converts ISO-8601 strings in `attrs` to times (blank -> nil); raises UnprocessableError for garbage.
    def parse_times(attrs)
      attrs.to_h do |key, value|
        next [key, value] unless Attributes::TIME_FIELDS.include?(key.to_sym)
        next [key, nil] if value.blank?

        parsed = value.respond_to?(:acts_like_time?) && value.acts_like_time? ? value : Time.zone.parse(value.to_s)
        raise UnprocessableError, "#{key} is not a valid date and time (use ISO-8601, e.g. 2026-11-01T14:00:00+05:30)." unless parsed

        [key, parsed]
      end
    end

    # When only the start is given the rest follows the usual pattern: window end = start + duration,
    # hard end = window end + 15 min buffer, hard login = start + 30 min (never after the hard end).
    def fill_defaults(exam)
      return unless exam.window_start_at

      exam.window_end_at ||= exam.window_start_at + exam.duration_minutes.minutes
      exam.hard_end_at ||= exam.window_end_at + BUFFER
      exam.hard_login_at ||= [exam.window_start_at + LOGIN_GRACE, exam.hard_end_at].min
    end

    def changed?(exam)
      (FIELDS + [:duration_minutes]).any? { |f| exam.attribute_changed?(f) }
    end
  end
end
