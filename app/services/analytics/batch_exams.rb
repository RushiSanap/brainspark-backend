module Analytics
  # The exams a batch has been assigned: published exams that have started, containing at least one student who is
  # currently in the batch. Teachers only see exams they created.
  module BatchExams
    def self.relation(access, batch_id, now: Time.current)
      roster = ExamStudent.joins('JOIN student_profiles sp ON sp.user_id = exam_students.student_id').where(sp: { batch_id: batch_id })
      access.exam_scope.where(status: 'published').where(exams: { window_start_at: ..now }).where(id: roster.select(:exam_id))
            .order(Arel.sql('COALESCE(exams.window_start_at, exams.created_at) DESC, exams.id DESC'))
    end

    def self.recent(access, batch_id, limit, now: Time.current)
      relation(access, batch_id, now: now).limit(limit).to_a.reverse
    end
  end
end
