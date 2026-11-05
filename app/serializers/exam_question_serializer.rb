# One entry of the review list ("Review & replace"): the question as a student sees it plus the answer key, solution and
# bank statistics.
# object: ExamQuestion (preload question: [subject section chapter topic], question_version: [...])
class ExamQuestionSerializer < BaseSerializer
  def as_json(*)
    eq = object
    q = eq.question
    {
      exam_question_id: eq.id, question_code: q.code, position: eq.position, part: { id: eq.exam_part_id, name: eq.exam_part.name },
      locked: eq.locked, source: eq.source, rule_key: eq.rule_key, marks: eq.marks.to_f, negative_marks: eq.negative_marks.to_f,
      marks_overridden: eq.marks_overridden, key_overridden: eq.key_override.present?,
      question: StudentQuestionSerializer.new(eq.question_version, exam_question: eq, number: eq.position,
                                                                   include_key: true, include_solution: true).as_json,
      tags: tags(q), accuracy: q.accuracy, usage_count: q.usage_count, last_used_at: time(q.last_used_at)
    }
  end

  private

  def tags(question)
    {
      subject: ref(question.subject), section: ref(question.section), chapter: ref(question.chapter), topic: ref(question.topic),
      difficulty: question.difficulty, answer_type: question.answer_type, source: question.source, year: question.year,
      labels: question.tags
    }
  end

  def ref(record)
    { id: record.id, name: record.name }
  end
end
