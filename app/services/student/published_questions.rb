module Student
  # Questions a student may see again after results are published (bookmarks, wrong-question practice).
  # Visibility always follows the exam: answers / solutions only when the exam shows them.
  class PublishedQuestions
    def initialize(student:, now: Time.current)
      @student = student
      @now = now
    end

    # Exams where the student has a finished attempt and the results are out (demo exams never count).
    def exam_ids
      Exam.where(is_demo: false, status: 'published').where(results_published_at: ..@now)
          .where(id: Attempt.where(student_id: @student.id, status: %w[submitted auto_submitted]).select(:exam_id)).select(:id)
    end

    # The student's latest finished attempt per published exam.
    def attempt_ids
      Attempt.where(student_id: @student.id, status: %w[submitted auto_submitted], exam_id: exam_ids)
             .select('DISTINCT ON (attempts.exam_id) attempts.id').order('attempts.exam_id, attempts.attempt_number DESC')
    end

    # The ExamQuestion to show for a question: the one in the given exam, else the most recent published exam containing it.
    def exam_question_for(question_id, exam_id: nil)
      scope = ExamQuestion.where(exam_id: exam_ids, question_id: question_id).includes(:exam, :question, :question_version)
      scope = scope.where(exam_id: exam_id) if exam_id
      scope.order(exam_id: :desc).first
    end

    def exam_questions_by_question(question_ids)
      ExamQuestion.where(exam_id: exam_ids, question_id: question_ids).includes(:exam, :question, { question_version: version_includes })
                  .order(exam_id: :desc).group_by(&:question_id)
    end

    def version_includes
      [:question, { question_image_attachment: :blob }, { reference_images_attachments: :blob }, { solution_image_attachment: :blob },
       { options: { image_attachment: :blob } }]
    end
  end
end
