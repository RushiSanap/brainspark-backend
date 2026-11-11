module Exams
  # Which Exam columns the builder may write, grouped by the wizard step they belong to.
  module Attributes
    DETAILS = %i[title description instructions category target_exam_id scope_subject_id scope_section_id scope_chapter_id
                 scope_topic_id].freeze
    PATTERN = %i[selection_mode total_questions total_marks marks_per_question negative_marking negative_marks multiple_scheme
                 numerical_negative].freeze
    SCHEDULE = %i[duration_minutes window_start_at window_end_at hard_login_at hard_end_at].freeze
    BEHAVIOUR = %i[navigation allow_back shuffle_questions shuffle_options early_submit early_submit_after_minutes part_wise_timing
                   part_switching timer_mode heartbeat_timeout_seconds max_pauses max_paused_seconds count_marked_answered calculator
                   scratchpad fullscreen_required tab_switch_limit auto_submit_on_violations watermark].freeze
    RESULT = %i[result_publish_mode result_publish_at result_visibility show_solutions show_answers allow_objections
                objection_deadline_at].freeze
    TIME_FIELDS = %i[window_start_at window_end_at hard_login_at hard_end_at result_publish_at objection_deadline_at].freeze
    MARKING_FIELDS = %i[total_questions total_marks marks_per_question negative_marking negative_marks numerical_negative].freeze
    SINGLE_SUBJECT_CATEGORIES = %w[subject_test section_test chapter_test topic_test].freeze
    # How many syllabus levels a scoped category picks: subject, then section, chapter, topic.
    SCOPE_DEPTH = { 'subject_test' => 1, 'section_test' => 2, 'chapter_test' => 3, 'topic_test' => 4 }.freeze

    ALL = (DETAILS + PATTERN + SCHEDULE + BEHAVIOUR + RESULT).freeze

    # Fields that may still change while a published exam has not started / after its window opened.
    BEFORE_START = (%i[title description instructions target_exam_id] + SCHEDULE + BEHAVIOUR + RESULT).freeze
    AFTER_START = (%i[hard_end_at] + RESULT).freeze

    def self.permitted(user)
      user.admin? ? ALL + [:is_demo] : ALL
    end
  end
end
