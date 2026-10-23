module Questions
  # Syncs a question's target exams and classes (grades). nil means "leave as is".
  module Taggings
    module_function

    def sync(question, target_exam_ids: nil, grade_ids: nil)
      assign(question, :target_exams, TargetExam, target_exam_ids, 'target exam') unless target_exam_ids.nil?
      assign(question, :grades, Grade, grade_ids, 'class') unless grade_ids.nil?
    end

    def assign(question, association, klass, ids, label)
      ids = Array(ids).uniq
      found = klass.unscoped.where(id: ids).pluck(:id)
      missing = ids - found
      raise UnprocessableError, "Unknown #{label} id#{'s' if missing.size > 1}: #{missing.join(', ')}." if missing.any?

      question.public_send("#{association.to_s.singularize}_ids=", ids)
    end
  end
end
