module Api
  module V1
    # Attendance registers. Staff mark students of the batches they can see; only admins mark teachers.
    class AttendanceController < ApplicationController
      before_action :require_staff!
      before_action :require_admin!, only: %i[teachers save_teachers]

      # GET /api/v1/attendance/students?batch_id=&date=&period=
      def students
        batch = visible_batch!(params[:batch_id])
        date = parse_date(params[:date])
        period = period_param
        session = AttendanceSession.find_by(batch: batch, date: date, period: period)
        statuses = session ? session.records.pluck(:user_id, :status).to_h : {}
        roster = batch.student_profiles.joins(:user).where(users: { active: true }).includes(:user)
                      .order(Arel.sql('student_profiles.roll_number NULLS LAST'), 'users.name')
        render json: { data: {
          batch: { id: batch.id, name: batch.name }, date: date.iso8601, period: period, taken: !session.nil?,
          students: roster.map { |p| { id: p.user_id, name: p.user.name, roll_number: p.roll_number, status: statuses[p.user_id] } }
        } }
      end

      # PUT /api/v1/attendance/students { batch_id, date, period, records: [{ user_id, status }] }
      def save_students
        batch = visible_batch!(params.expect(:batch_id))
        session = Attendance::SaveStudents.call(user: current_user, batch: batch, date: parse_date(params[:date]), period: period_param,
                                                records: records_param)
        audit!('attendance.students', session, metadata: { batch_id: batch.id, date: session.date.iso8601, period: session.period })
        render json: { data: { saved: session.records.count } }
      end

      # GET /api/v1/attendance/teachers?date=
      def teachers
        date = parse_date(params[:date])
        marks = TeacherAttendanceRecord.where(date: date).pluck(:user_id, :status).to_h
        people = User.where(role: 'teacher', active: true).order(:name)
        render json: { data: { date: date.iso8601, teachers: people.map { |u| { id: u.id, name: u.name, status: marks[u.id] } } } }
      end

      # PUT /api/v1/attendance/teachers { date, records: [{ user_id, status }] }
      def save_teachers
        saved = Attendance::SaveTeachers.call(user: current_user, date: parse_date(params[:date]), records: records_param)
        audit!('attendance.teachers', nil, metadata: { date: params[:date], count: saved })
        render json: { data: { saved: saved } }
      end

      # GET /api/v1/attendance/students/:student_id/report: the student's marks across every register of their batch.
      def student_report # rubocop:disable Metrics/AbcSize
        student = User.where(role: 'student').find(params.expect(:student_id))
        profile = student.student_profile
        raise ActiveRecord::RecordNotFound, "Couldn't find student" unless profile&.batch

        visible_batch!(profile.batch_id)
        records = AttendanceRecord.joins(:attendance_session).where(user_id: student.id,
                                                                    attendance_sessions: { batch_id: profile.batch_id })
        counts = AttendanceRecord::STATUSES.index_with { |st| records.where(status: st).count }
        total = counts.values.sum
        recent = records.includes(:attendance_session).order('attendance_sessions.date DESC', 'attendance_sessions.period').limit(10)
        render json: { data: {
          total: total, counts: counts,
          present_pct: total.zero? ? nil : ((counts['present'] + counts['late']) * 100.0 / total).round(1),
          recent: recent.map { |r| { date: r.attendance_session.date.iso8601, period: r.attendance_session.period, status: r.status } }
        } }
      end

      # GET /api/v1/attendance/export?batch_id=&from=&to=: the marks of one batch between two dates, as CSV (one row per mark)
      def export
        batch = visible_batch!(params.expect(:batch_id))
        from = parse_date(params.expect(:from))
        to = parse_date(params.expect(:to))
        raise UnprocessableError, 'from must be on or before to' if from > to

        csv = Attendance::ExportCsv.call(batch: batch, from: from, to: to)
        name = "attendance-#{batch.name.parameterize}-#{from.iso8601}-#{to.iso8601}.csv"
        response.headers['Content-Disposition'] = %(attachment; filename="#{name}")
        render body: csv, content_type: 'text/csv'
      end

      private

      # A teacher may mark only the batches they teach (the same list as the batch pages); an admin any batch.
      def visible_batch!(id)
        batch = Batch.find(id)
        visible = current_user.visible_batch_ids
        raise CanCan::AccessDenied if visible&.exclude?(batch.id)

        batch
      end

      def parse_date(value)
        return Time.zone.today if value.blank?

        Date.iso8601(value.to_s)
      rescue Date::Error
        raise UnprocessableError, 'date must be an ISO date (YYYY-MM-DD)'
      end

      def period_param
        period = params[:period].presence || 'morning'
        raise UnprocessableError, 'period must be morning or afternoon' unless AttendanceSession::PERIODS.include?(period)

        period
      end

      def records_param
        Array(params[:records]).map { |r| { user_id: r[:user_id].to_i, status: r[:status].to_s } }
      end
    end
  end
end
