# One row of the exam list (and the base of ExamDetailSerializer).
# object: Exam; options: stats: { counts from Exams::Stats for this exam } (computed when missing)
class ExamSerializer < BaseSerializer
  def as_json(*) # rubocop:disable Metrics/AbcSize
    exam = object
    stats = options[:stats] || Exams::Stats.call([exam])[exam.id]
    {
      id: exam.id, title: exam.title, category: exam.category, status: exam.status, phase: exam.phase, is_demo: exam.is_demo,
      selection_mode: exam.selection_mode,
      target_exam: exam.target_exam && { id: exam.target_exam.id, name: exam.target_exam.name },
      total_questions: exam.total_questions, total_marks: exam.total_marks.to_f, marks_per_question: exam.marks_per_question.to_f,
      negative_marking: exam.negative_marking, negative_marks: exam.negative_marks.to_f, duration_minutes: exam.duration_minutes,
      window_start_at: time(exam.window_start_at), window_end_at: time(exam.window_end_at),
      hard_login_at: time(exam.hard_login_at), hard_end_at: time(exam.hard_end_at),
      counts: stats.slice(:parts, :questions, :manual, :random, :locked), roster_size: stats[:roster_size],
      creator: { id: exam.creator_id, name: exam.creator.name },
      published_at: time(exam.published_at), created_at: time(exam.created_at), updated_at: time(exam.updated_at)
    }
  end
end
