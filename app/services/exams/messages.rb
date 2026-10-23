module Exams
  # Notification texts for exam events.
  module Messages
    module_function

    def stamp(time)
      time.in_time_zone.strftime('%a %d %b %Y, %-I:%M %p')
    end

    def scheduled_body(exam)
      "#{exam.title} is scheduled for #{stamp(exam.window_start_at)}. Duration: #{exam.duration_minutes} minutes. " \
        "You must start by #{stamp(exam.hard_login_at)}."
    end

    def rescheduled_body(exam)
      "#{exam.title} has new timings: starts #{stamp(exam.window_start_at)}, start by #{stamp(exam.hard_login_at)}, " \
        "ends by #{stamp(exam.hard_end_at)}. Duration: #{exam.duration_minutes} minutes."
    end

    def reminder_body(exam, label, start_at)
      "#{exam.title} starts #{label} (#{stamp(start_at)}). Duration: #{exam.duration_minutes} minutes."
    end

    # Sends `kind` to every student currently on the exam's roster (optionally only some ids).
    def broadcast(exam, kind:, title:, body:, student_ids: nil)
      ids = student_ids || ExamStudent.where(exam_id: exam.id).pluck(:student_id)
      return 0 if ids.empty?

      Notifications::Broadcast.call(users: User.where(id: ids), kind: kind, title: title, body: body, data: { exam_id: exam.id },
                                    email: true)
    end
  end
end
