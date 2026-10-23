# rubocop:disable Layout/LineLength
# Builds exams with real questions for the exam-taking engine specs.
#
#   exam = build_engine_exam(parts: [{ name: 'Physics', questions: [{ type: 'single', key: ['A'] }, { type: 'numerical', answer: 5 }] }],
#                            negative_marking: true, negative_marks: 1)
#   student = create(:eng_student); roster!(exam, student)
module EngineHelpers
  def t0 = Time.zone.local(2026, 11, 2, 14, 0)

  def at_time(hour, minute = 0, second = 0)
    Time.zone.local(2026, 11, 2, hour, minute, second)
  end

  # Each question spec: type (single|multiple|numerical), key (labels), answer / min / max (numerical), marks, negative,
  # option_mode, topic, dropped_mode
  def build_engine_exam(parts: nil, **attrs)
    parts ||= [{ name: 'Physics', questions: Array.new(3) { { type: 'single', key: ['A'] } } }]
    exam = create(:eng_exam, **attrs.except(:topic))
    parts.each_with_index do |spec, idx|
      part = create(:eng_part, exam: exam, name: spec[:name] || "Part #{idx + 1}", position: idx + 1, duration_minutes: spec[:duration_minutes],
                               subject: spec[:subject] || create(:subject))
      spec[:questions].each { |q| add_engine_question(exam, part, q) }
    end
    exam.update_columns(total_questions: exam.exam_questions.count, total_marks: exam.exam_questions.sum(:marks)) # rubocop:disable Rails/SkipsModelValidations
    exam.reload
  end

  def add_engine_question(exam, part, spec) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
    topic = spec[:topic] || create(:topic)
    type = spec[:type] || 'single'
    question = Question.create!(topic: topic, nature: 'objective', answer_type: type, status: 'ready')
    version = QuestionVersion.create!(
      question: question, version_number: 1, option_count: 4, option_mode: spec[:option_mode] || 'in_image', question_text: 'Q?',
      correct_options: type == 'numerical' ? [] : Array(spec[:key] || ['A']), numeric_answer: spec[:answer], numeric_min: spec[:min],
      numeric_max: spec[:max], solution_text: 'Because.'
    )
    question.update_columns(current_version_id: version.id) # rubocop:disable Rails/SkipsModelValidations
    ExamQuestion.create!(exam: exam, exam_part: part, question: question, question_version: version, position: exam.exam_questions.count + 1,
                         marks: spec[:marks] || 4, negative_marks: spec[:negative] || 0, dropped_mode: spec[:dropped_mode] || 'none')
  end

  def roster!(exam, student, **attrs)
    ExamStudent.create!(exam: exam, student: student, **attrs)
  end

  def student_headers(student)
    auth_headers(student)
  end

  def start_attempt!(exam, student, at: t0 + 5.minutes)
    attempt = nil
    travel_to(at) { attempt = Attempts::Start.call(student: student, exam: exam, accepted_instructions: true).attempt }
    attempt
  end

  def answer!(attempt, exam_question, action: 'save', seq: nil, **values)
    seq ||= (attempt.responses.maximum(:client_seq) || 0) + 1
    Attempts::RecordResponse.call(attempt: attempt,
                                  items: [{ exam_question_id: exam_question.id, action: action,
                                            client_seq: seq }.merge(values)])
  end

  def put_response(attempt, exam_question_id, headers:, **body)
    put "/api/v1/student/attempts/#{attempt.id}/responses/#{exam_question_id}", params: body, headers: headers, as: :json
  end
end

RSpec.configure do |config|
  config.include EngineHelpers
  config.include ActiveSupport::Testing::TimeHelpers
end

# Finishes an attempt with the given answers: { exam_question => ['A'] | 12.5 | [['A'], :answered_marked] }, then evaluates it (inline).
module EngineAnswering
  def submit_with!(exam, student, answers = {}, at: at_time(14, 5), submit_at: at + 30.minutes, reason: 'student') # rubocop:disable Metrics/ParameterLists
    attempt = start_attempt!(exam, student, at: at)
    answers.each do |eq, value|
      value, status = value if value.is_a?(Array) && value.last.is_a?(Symbol)
      response = attempt.responses.find_by!(exam_question_id: eq.id)
      attrs = value.is_a?(Numeric) ? { numeric_value: value } : { selected_options: Array(value) }
      response.update!(attrs.merge(status: (status || :answered).to_s, time_spent_seconds: 30))
    end
    travel_to(submit_at) { Attempts::Finalizer.call(attempt: attempt, reason: reason) }
    attempt.reload
  end
end

RSpec.configure { |config| config.include EngineAnswering }

# Writes real request/response pairs to tmp/doc_examples when DOC_EXAMPLES=1, used to build docs/api/student.md.
module DocExamples
  def capture(name, body: nil)
    return unless ENV['DOC_EXAMPLES']

    dir = Rails.root.join('tmp/doc_examples')
    FileUtils.mkdir_p(dir)
    parsed = response.body.start_with?('{', '[') ? JSON.parse(response.body) : "(#{response.media_type}, #{response.body.bytesize} bytes)"
    File.write(dir.join("#{name}.json"),
               JSON.pretty_generate(method: request.request_method, path: request.path, request_body: body, status: response.status,
                                    response: parsed))
  end
end

RSpec.configure { |config| config.include DocExamples, type: :request }
# rubocop:enable Layout/LineLength
