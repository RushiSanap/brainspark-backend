module Analytics
  # Exams assigned vs attempted, per student and per batch, over published exams that have started
  # (window_start_at <= now) within the optional from/to dates (on window_start_at).
  class Attendance < BaseService
    def initialize(access:, batch_id: nil, from: nil, to: nil, now: Time.current)
      super()
      @access = access
      @batch = batch_id.present? ? access.batch!(batch_id) : nil
      @from = parse_date(from)&.beginning_of_day
      @to = parse_date(to)&.end_of_day
      @now = now
    end

    def call
      { batches: batches, students: students }
    end

    private

    def parse_date(value)
      return nil if value.blank?

      Time.zone.parse(Date.iso8601(value.to_s).to_s)
    rescue Date::Error
      raise UnprocessableError, 'from/to must be ISO dates (YYYY-MM-DD)'
    end

    def relation
      rel = Roster.base.where(exam_id: @access.exam_scope.select(:id))
                  .where("exams.status = 'published' AND exams.window_start_at <= ?", @now)
      rel = rel.where(exams: { window_start_at: @from.. }) if @from
      rel = rel.where(exams: { window_start_at: ..@to }) if @to
      rel = rel.where(b: { id: @batch.id }) if @batch
      ids = @access.people_batch_ids
      ids.nil? ? rel : rel.where(b: { id: ids })
    end

    def students
      rows = relation.group('exam_students.student_id', 'u.name', 'sp.roll_number', 'b.id', 'b.name', 'l.name').order('b.name', 'u.name')
                     .select(Arel.sql('exam_students.student_id AS sid, u.name AS uname, sp.roll_number AS roll, ' \
                                      'b.id AS bid, b.name AS bname, l.name AS lname, COUNT(*) AS assigned, COUNT(la.id) AS attempted'))
      rows.map do |row|
        { student: { id: row[:sid], name: row[:uname], roll_number: row[:roll] }, batch: row[:bid] && { id: row[:bid], name: row[:bname] },
          location: row[:lname], assigned: row[:assigned], attempted: row[:attempted], absent: row[:assigned] - row[:attempted],
          rate: rate(row[:attempted], row[:assigned]) }
      end
    end

    def batches
      rows = relation.group('b.id', 'b.name', 'b.batch_type', 'l.name').order('b.name')
                     .select(Arel.sql('b.id AS bid, b.name AS bname, b.batch_type AS btype, l.name AS lname, ' \
                                      'COUNT(DISTINCT exam_students.student_id) AS students, ' \
                                      'COUNT(DISTINCT exam_students.exam_id) AS exams, COUNT(*) AS assigned, COUNT(la.id) AS attempted'))
      rows.map do |row|
        { id: row[:bid], name: row[:bname], batch_type: row[:btype], location: row[:lname], students: row[:students], exams: row[:exams],
          assigned: row[:assigned], attempted: row[:attempted], absent: row[:assigned] - row[:attempted],
          participation_rate: rate(row[:attempted], row[:assigned]) }
      end
    end

    def rate(attempted, assigned)
      assigned.positive? ? (attempted * 100.0 / assigned).round(2) : nil
    end
  end
end
