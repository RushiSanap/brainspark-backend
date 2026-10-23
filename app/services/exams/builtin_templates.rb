module Exams
  # Ready-made exam patterns offered next to the templates teachers/admins save themselves.
  # Parts reference subjects by name; the subject is linked when a subject of that name exists.
  module BuiltinTemplates
    module_function

    def all
      [neet, mht_cet, jee_main]
    end

    def find(id)
      all.find { |t| t[:id] == id.to_s }
    end

    def part(name, count, subject: name, marks: nil, negative: nil)
      { 'name' => name, 'subject_name' => subject, 'question_count' => count, 'duration_minutes' => nil,
        'marks_per_question' => marks, 'negative_marks' => negative }
    end

    def neet
      build('builtin:neet', 'NEET (UG) full mock', 'NEET pattern: 180 questions, 720 marks, +4 / -1, 200 minutes.',
            { 'category' => 'full_mock', 'target_exam_name' => 'NEET', 'total_questions' => 180, 'total_marks' => 720,
              'marks_per_question' => 4, 'negative_marking' => true, 'negative_marks' => 1, 'numerical_negative' => false,
              'duration_minutes' => 200,
              'parts' => [part('Physics', 45), part('Chemistry', 45), part('Biology', 90)] })
    end

    def mht_cet
      build('builtin:mht_cet_pcm', 'MHT-CET (PCM) full mock', 'MHT-CET PCM pattern: +1 / 0, Mathematics 50 questions at +2, 180 minutes.',
            { 'category' => 'full_mock', 'target_exam_name' => 'MHT-CET', 'total_questions' => 150, 'total_marks' => 200,
              'marks_per_question' => 1, 'negative_marking' => false, 'negative_marks' => 0, 'numerical_negative' => false,
              'duration_minutes' => 180,
              'parts' => [part('Physics', 50), part('Chemistry', 50), part('Mathematics', 50, marks: 2)] })
    end

    def jee_main
      numerical = ->(name, subject) { part("#{name} - Numerical", 5, subject: subject, negative: 0) }
      build('builtin:jee_main', 'JEE Main full mock',
            'JEE Main pattern: per subject 20 MCQ (+4 / -1) and 5 numerical (+4, no negative), 180 minutes.',
            { 'category' => 'full_mock', 'target_exam_code' => 'JEE-MAIN', 'total_questions' => 75, 'total_marks' => 300,
              'marks_per_question' => 4,
              'negative_marking' => true, 'negative_marks' => 1, 'numerical_negative' => false, 'duration_minutes' => 180,
              'parts' => [part('Physics - MCQ', 20, subject: 'Physics'), numerical.call('Physics', 'Physics'),
                          part('Chemistry - MCQ', 20, subject: 'Chemistry'), numerical.call('Chemistry', 'Chemistry'),
                          part('Mathematics - MCQ', 20, subject: 'Mathematics'), numerical.call('Mathematics', 'Mathematics')] })
    end

    def build(id, name, description, config)
      { id: id, name: name, description: description, builtin: true, creator_id: nil, config: config }
    end
  end
end
