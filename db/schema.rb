# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_26_100001) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_trgm"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "announcements", force: :cascade do |t|
    t.bigint "author_id", null: false
    t.string "title", null: false
    t.text "body", null: false
    t.jsonb "audience", default: {}, null: false
    t.datetime "published_at"
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_announcements_on_author_id"
  end

  create_table "attempt_events", force: :cascade do |t|
    t.bigint "attempt_id", null: false
    t.string "kind", null: false
    t.jsonb "data", default: {}, null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.index ["attempt_id", "kind"], name: "index_attempt_events_on_attempt_id_and_kind"
    t.index ["attempt_id"], name: "index_attempt_events_on_attempt_id"
  end

  create_table "attempts", force: :cascade do |t|
    t.bigint "exam_id", null: false
    t.bigint "student_id", null: false
    t.integer "attempt_number", default: 1, null: false
    t.string "status", default: "in_progress", null: false
    t.datetime "started_at", null: false
    t.datetime "effective_end_at", null: false
    t.integer "base_duration_seconds", null: false
    t.integer "extra_seconds", default: 0, null: false
    t.datetime "paused_at"
    t.integer "total_paused_seconds", default: 0, null: false
    t.integer "pause_count", default: 0, null: false
    t.datetime "last_heartbeat_at"
    t.datetime "submitted_at"
    t.string "submit_reason"
    t.bigint "question_order", default: [], null: false, array: true
    t.jsonb "option_orders", default: {}, null: false
    t.jsonb "part_state", default: {}, null: false
    t.bigint "current_exam_question_id"
    t.string "ip_address"
    t.string "user_agent"
    t.integer "violation_count", default: 0, null: false
    t.bigint "auth_session_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["auth_session_id"], name: "index_attempts_on_auth_session_id"
    t.index ["exam_id", "student_id", "attempt_number"], name: "index_attempts_on_exam_id_and_student_id_and_attempt_number", unique: true
    t.index ["exam_id"], name: "index_attempts_on_exam_id"
    t.index ["status", "effective_end_at"], name: "index_attempts_on_status_and_effective_end_at"
    t.index ["student_id"], name: "index_attempts_on_student_id"
  end

  create_table "attendance_records", force: :cascade do |t|
    t.bigint "attendance_session_id", null: false
    t.bigint "user_id", null: false
    t.string "status", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["attendance_session_id", "user_id"], name: "index_attendance_records_on_attendance_session_id_and_user_id", unique: true
    t.index ["attendance_session_id"], name: "index_attendance_records_on_attendance_session_id"
    t.index ["user_id"], name: "index_attendance_records_on_user_id"
  end

  create_table "attendance_sessions", force: :cascade do |t|
    t.bigint "batch_id", null: false
    t.date "date", null: false
    t.string "period", default: "morning", null: false
    t.bigint "taken_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["batch_id", "date", "period"], name: "index_attendance_sessions_on_batch_id_and_date_and_period", unique: true
    t.index ["batch_id"], name: "index_attendance_sessions_on_batch_id"
    t.index ["taken_by_id"], name: "index_attendance_sessions_on_taken_by_id"
  end

  create_table "audit_logs", force: :cascade do |t|
    t.bigint "actor_id"
    t.string "action", null: false
    t.string "auditable_type"
    t.bigint "auditable_id"
    t.jsonb "changeset", default: {}, null: false
    t.jsonb "metadata", default: {}, null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.index ["action"], name: "index_audit_logs_on_action"
    t.index ["actor_id"], name: "index_audit_logs_on_actor_id"
    t.index ["auditable_type", "auditable_id"], name: "index_audit_logs_on_auditable_type_and_auditable_id"
    t.index ["created_at"], name: "index_audit_logs_on_created_at"
  end

  create_table "auth_sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token_digest", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "last_seen_at"
    t.datetime "expires_at", null: false
    t.datetime "revoked_at"
    t.string "revoked_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token_digest"], name: "index_auth_sessions_on_token_digest", unique: true
    t.index ["user_id"], name: "index_auth_sessions_on_user_id"
  end

  create_table "batch_enrollments", force: :cascade do |t|
    t.bigint "student_profile_id", null: false
    t.bigint "batch_id", null: false
    t.date "started_on", null: false
    t.date "ended_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["batch_id"], name: "index_batch_enrollments_on_batch_id"
    t.index ["student_profile_id"], name: "index_batch_enrollments_on_student_profile_id"
  end

  create_table "batch_subjects", force: :cascade do |t|
    t.bigint "batch_id", null: false
    t.bigint "subject_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["batch_id", "subject_id"], name: "index_batch_subjects_on_batch_id_and_subject_id", unique: true
    t.index ["batch_id"], name: "index_batch_subjects_on_batch_id"
    t.index ["subject_id"], name: "index_batch_subjects_on_subject_id"
  end

  create_table "batches", force: :cascade do |t|
    t.bigint "course_id", null: false
    t.string "name", null: false
    t.string "batch_type", default: "standard", null: false
    t.string "academic_year", null: false
    t.boolean "active", default: true, null: false
    t.date "starts_on"
    t.date "ends_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "default_batch", default: false, null: false
    t.index ["course_id", "batch_type", "name", "academic_year"], name: "index_batches_uniqueness", unique: true
    t.index ["course_id"], name: "index_batches_on_course_id"
    t.index ["course_id"], name: "index_batches_one_default_per_class", unique: true, where: "default_batch"
  end

  create_table "bookmarks", force: :cascade do |t|
    t.bigint "student_id", null: false
    t.bigint "question_id", null: false
    t.bigint "exam_id"
    t.text "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["exam_id"], name: "index_bookmarks_on_exam_id"
    t.index ["question_id"], name: "index_bookmarks_on_question_id"
    t.index ["student_id", "question_id"], name: "index_bookmarks_on_student_id_and_question_id", unique: true
    t.index ["student_id"], name: "index_bookmarks_on_student_id"
  end

  create_table "chapter_grades", force: :cascade do |t|
    t.bigint "chapter_id", null: false
    t.bigint "grade_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chapter_id", "grade_id"], name: "index_chapter_grades_on_chapter_id_and_grade_id", unique: true
    t.index ["chapter_id"], name: "index_chapter_grades_on_chapter_id"
    t.index ["grade_id"], name: "index_chapter_grades_on_grade_id"
  end

  create_table "chapters", force: :cascade do |t|
    t.bigint "section_id", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["section_id", "name"], name: "index_chapters_on_section_id_and_name", unique: true
    t.index ["section_id"], name: "index_chapters_on_section_id"
  end

  create_table "course_subjects", force: :cascade do |t|
    t.bigint "course_id", null: false
    t.bigint "subject_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["course_id", "subject_id"], name: "index_course_subjects_on_course_id_and_subject_id", unique: true
    t.index ["course_id"], name: "index_course_subjects_on_course_id"
    t.index ["subject_id"], name: "index_course_subjects_on_subject_id"
  end

  create_table "courses", force: :cascade do |t|
    t.bigint "location_id", null: false
    t.bigint "grade_id", null: false
    t.string "name", null: false
    t.text "description"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "has_batches", default: true, null: false
    t.boolean "has_batch_types", default: false, null: false
    t.string "batch_types", default: [], null: false, array: true
    t.string "batch_names", default: [], null: false, array: true
    t.index ["grade_id"], name: "index_courses_on_grade_id"
    t.index ["location_id", "grade_id"], name: "index_courses_one_per_location_and_grade", unique: true
    t.index ["location_id"], name: "index_courses_on_location_id"
  end

  create_table "device_tokens", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token", null: false
    t.string "platform", null: false
    t.datetime "last_seen_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token"], name: "index_device_tokens_on_token", unique: true
    t.index ["user_id"], name: "index_device_tokens_on_user_id"
  end

  create_table "exam_assignments", force: :cascade do |t|
    t.bigint "exam_id", null: false
    t.string "assignable_type", null: false
    t.bigint "assignable_id", null: false
    t.bigint "location_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "exam_id, assignable_type, assignable_id, COALESCE(location_id, (0)::bigint)", name: "index_exam_assignments_unique_target", unique: true
    t.index ["exam_id"], name: "index_exam_assignments_on_exam_id"
    t.index ["location_id"], name: "index_exam_assignments_on_location_id"
  end

  create_table "exam_grades", force: :cascade do |t|
    t.bigint "exam_id", null: false
    t.bigint "grade_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["exam_id", "grade_id"], name: "index_exam_grades_on_exam_id_and_grade_id", unique: true
    t.index ["exam_id"], name: "index_exam_grades_on_exam_id"
    t.index ["grade_id"], name: "index_exam_grades_on_grade_id"
  end

  create_table "exam_parts", force: :cascade do |t|
    t.bigint "exam_id", null: false
    t.bigint "subject_id"
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.integer "question_count", default: 0, null: false
    t.integer "duration_minutes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "marks_per_question", precision: 8, scale: 2
    t.decimal "negative_marks", precision: 8, scale: 2
    t.boolean "shares_timer", default: false, null: false
    t.index ["exam_id"], name: "index_exam_parts_on_exam_id"
    t.index ["subject_id"], name: "index_exam_parts_on_subject_id"
  end

  create_table "exam_questions", force: :cascade do |t|
    t.bigint "exam_id", null: false
    t.bigint "exam_part_id", null: false
    t.bigint "question_id", null: false
    t.bigint "question_version_id", null: false
    t.integer "position", default: 0, null: false
    t.decimal "marks", precision: 8, scale: 2, default: "1.0", null: false
    t.decimal "negative_marks", precision: 8, scale: 2, default: "0.0", null: false
    t.boolean "locked", default: false, null: false
    t.string "source", default: "manual", null: false
    t.string "rule_key"
    t.jsonb "key_override"
    t.string "dropped_mode", default: "none", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "marks_overridden", default: false, null: false
    t.index ["exam_id", "position"], name: "index_exam_questions_on_exam_id_and_position"
    t.index ["exam_id", "question_id"], name: "index_exam_questions_on_exam_id_and_question_id", unique: true
    t.index ["exam_id"], name: "index_exam_questions_on_exam_id"
    t.index ["exam_part_id"], name: "index_exam_questions_on_exam_part_id"
    t.index ["question_id"], name: "index_exam_questions_on_question_id"
    t.index ["question_version_id"], name: "index_exam_questions_on_question_version_id"
  end

  create_table "exam_students", force: :cascade do |t|
    t.bigint "exam_id", null: false
    t.bigint "student_id", null: false
    t.integer "compensatory_minutes", default: 0, null: false
    t.boolean "allow_past_hard_end", default: false, null: false
    t.datetime "window_start_override_at"
    t.datetime "hard_login_override_at"
    t.datetime "hard_end_override_at"
    t.string "source", default: "assignment", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "reminder_24h_sent_at"
    t.datetime "reminder_1h_sent_at"
    t.integer "retest_attempt_number"
    t.datetime "retest_allowed_from"
    t.index ["exam_id", "student_id"], name: "index_exam_students_on_exam_id_and_student_id", unique: true
    t.index ["exam_id"], name: "index_exam_students_on_exam_id"
    t.index ["student_id"], name: "index_exam_students_on_student_id"
  end

  create_table "exam_templates", force: :cascade do |t|
    t.string "name", null: false
    t.bigint "creator_id"
    t.jsonb "config", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["creator_id"], name: "index_exam_templates_on_creator_id"
  end

  create_table "exams", force: :cascade do |t|
    t.string "title", null: false
    t.text "description"
    t.text "instructions"
    t.string "category", default: "custom", null: false
    t.bigint "target_exam_id"
    t.bigint "creator_id", null: false
    t.string "status", default: "draft", null: false
    t.boolean "is_demo", default: false, null: false
    t.string "selection_mode", default: "manual", null: false
    t.integer "total_questions", default: 0, null: false
    t.decimal "total_marks", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "marks_per_question", precision: 8, scale: 2, default: "1.0", null: false
    t.boolean "negative_marking", default: false, null: false
    t.decimal "negative_marks", precision: 8, scale: 2, default: "0.0", null: false
    t.string "multiple_scheme", default: "all_or_nothing", null: false
    t.boolean "numerical_negative", default: false, null: false
    t.integer "duration_minutes", default: 60, null: false
    t.datetime "window_start_at"
    t.datetime "window_end_at"
    t.datetime "hard_login_at"
    t.datetime "hard_end_at"
    t.string "navigation", default: "free", null: false
    t.boolean "allow_back", default: true, null: false
    t.boolean "shuffle_questions", default: false, null: false
    t.boolean "shuffle_options", default: false, null: false
    t.string "early_submit", default: "allowed", null: false
    t.integer "early_submit_after_minutes"
    t.boolean "part_wise_timing", default: false, null: false
    t.string "part_switching", default: "free", null: false
    t.string "timer_mode", default: "continuous", null: false
    t.integer "heartbeat_timeout_seconds", default: 30, null: false
    t.integer "max_pauses"
    t.integer "max_paused_seconds"
    t.boolean "count_marked_answered", default: true, null: false
    t.string "calculator", default: "none", null: false
    t.boolean "scratchpad", default: true, null: false
    t.string "result_publish_mode", default: "scheduled", null: false
    t.datetime "result_publish_at"
    t.datetime "results_published_at"
    t.string "result_visibility", default: "own_rank", null: false
    t.boolean "show_solutions", default: true, null: false
    t.boolean "show_answers", default: true, null: false
    t.boolean "allow_objections", default: false, null: false
    t.datetime "objection_deadline_at"
    t.boolean "fullscreen_required", default: true, null: false
    t.integer "tab_switch_limit"
    t.boolean "auto_submit_on_violations", default: false, null: false
    t.boolean "watermark", default: true, null: false
    t.datetime "published_at"
    t.datetime "cancelled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "scope_subject_id"
    t.bigint "scope_section_id"
    t.bigint "scope_chapter_id"
    t.bigint "scope_topic_id"
    t.index ["creator_id"], name: "index_exams_on_creator_id"
    t.index ["scope_chapter_id"], name: "index_exams_on_scope_chapter_id"
    t.index ["scope_section_id"], name: "index_exams_on_scope_section_id"
    t.index ["scope_subject_id"], name: "index_exams_on_scope_subject_id"
    t.index ["scope_topic_id"], name: "index_exams_on_scope_topic_id"
    t.index ["status"], name: "index_exams_on_status"
    t.index ["target_exam_id"], name: "index_exams_on_target_exam_id"
    t.index ["window_start_at"], name: "index_exams_on_window_start_at"
  end

  create_table "grades", force: :cascade do |t|
    t.integer "level", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["level"], name: "index_grades_on_level", unique: true
  end

  create_table "location_grades", force: :cascade do |t|
    t.bigint "location_id", null: false
    t.bigint "grade_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["grade_id"], name: "index_location_grades_on_grade_id"
    t.index ["location_id", "grade_id"], name: "index_location_grades_on_location_id_and_grade_id", unique: true
    t.index ["location_id"], name: "index_location_grades_on_location_id"
  end

  create_table "locations", force: :cascade do |t|
    t.string "name", null: false
    t.string "code"
    t.string "city"
    t.text "address"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_locations_on_lower_name", unique: true
    t.index ["code"], name: "index_locations_on_code", unique: true
  end

  create_table "notifications", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "kind", null: false
    t.string "title", null: false
    t.text "body"
    t.jsonb "data", default: {}, null: false
    t.datetime "read_at"
    t.datetime "emailed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "read_at"], name: "index_notifications_on_user_id_and_read_at"
    t.index ["user_id"], name: "index_notifications_on_user_id"
  end

  create_table "objections", force: :cascade do |t|
    t.bigint "exam_question_id", null: false
    t.bigint "student_id", null: false
    t.text "reason", null: false
    t.string "status", default: "pending", null: false
    t.text "resolution_note"
    t.bigint "resolved_by_id"
    t.datetime "resolved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["exam_question_id", "student_id"], name: "index_objections_on_exam_question_id_and_student_id", unique: true
    t.index ["exam_question_id"], name: "index_objections_on_exam_question_id"
    t.index ["resolved_by_id"], name: "index_objections_on_resolved_by_id"
    t.index ["student_id"], name: "index_objections_on_student_id"
  end

  create_table "question_downloads", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "kind", null: false
    t.string "status", default: "preparing", null: false
    t.string "filename"
    t.integer "question_count", default: 0, null: false
    t.string "summary", default: "", null: false
    t.jsonb "filters", default: {}, null: false
    t.boolean "include_answer_key", default: false, null: false
    t.text "error"
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "created_at"], name: "index_question_downloads_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_question_downloads_on_user_id"
  end

  create_table "question_grades", force: :cascade do |t|
    t.bigint "question_id", null: false
    t.bigint "grade_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["grade_id"], name: "index_question_grades_on_grade_id"
    t.index ["question_id", "grade_id"], name: "index_question_grades_on_question_id_and_grade_id", unique: true
    t.index ["question_id"], name: "index_question_grades_on_question_id"
  end

  create_table "question_options", force: :cascade do |t|
    t.bigint "question_version_id", null: false
    t.string "label", null: false
    t.text "body_text"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["question_version_id", "label"], name: "index_question_options_on_question_version_id_and_label", unique: true
    t.index ["question_version_id"], name: "index_question_options_on_question_version_id"
  end

  create_table "question_target_exams", force: :cascade do |t|
    t.bigint "question_id", null: false
    t.bigint "target_exam_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["question_id", "target_exam_id"], name: "index_qte_on_question_and_target_exam", unique: true
    t.index ["question_id"], name: "index_question_target_exams_on_question_id"
    t.index ["target_exam_id"], name: "index_question_target_exams_on_target_exam_id"
  end

  create_table "question_uploads", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token", null: false
    t.string "kind", default: "template", null: false
    t.integer "total_rows", default: 0, null: false
    t.integer "created_count", default: 0, null: false
    t.jsonb "result", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token"], name: "index_question_uploads_on_token", unique: true
    t.index ["user_id", "created_at"], name: "index_question_uploads_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_question_uploads_on_user_id"
  end

  create_table "question_versions", force: :cascade do |t|
    t.bigint "question_id", null: false
    t.integer "version_number", null: false
    t.string "display_mode", default: "image", null: false
    t.string "option_mode", default: "in_image", null: false
    t.integer "option_count", default: 4, null: false
    t.text "question_text"
    t.text "ocr_text"
    t.text "correct_options", default: [], null: false, array: true
    t.decimal "numeric_answer", precision: 20, scale: 6
    t.decimal "numeric_min", precision: 20, scale: 6
    t.decimal "numeric_max", precision: 20, scale: 6
    t.text "solution_text"
    t.text "model_answer"
    t.bigint "created_by_id"
    t.string "change_note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_question_versions_on_created_by_id"
    t.index ["ocr_text"], name: "index_question_versions_on_ocr_text", opclass: :gin_trgm_ops, using: :gin
    t.index ["question_id", "version_number"], name: "index_question_versions_on_question_id_and_version_number", unique: true
    t.index ["question_id"], name: "index_question_versions_on_question_id"
    t.index ["question_text"], name: "index_question_versions_on_question_text", opclass: :gin_trgm_ops, using: :gin
  end

  create_table "questions", force: :cascade do |t|
    t.bigint "subject_id", null: false
    t.bigint "section_id", null: false
    t.bigint "chapter_id", null: false
    t.bigint "topic_id", null: false
    t.string "nature", default: "objective", null: false
    t.string "answer_type", default: "single", null: false
    t.string "difficulty", default: "medium", null: false
    t.string "status", default: "draft", null: false
    t.string "source"
    t.integer "year"
    t.text "tags", default: [], null: false, array: true
    t.bigint "created_by_id"
    t.bigint "current_version_id"
    t.string "ocr_status", default: "pending", null: false
    t.string "review_reason"
    t.integer "usage_count", default: 0, null: false
    t.datetime "last_used_at"
    t.integer "attempt_count", default: 0, null: false
    t.integer "correct_count", default: 0, null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "code", limit: 6, null: false
    t.index ["chapter_id"], name: "index_questions_on_chapter_id"
    t.index ["code"], name: "index_questions_on_code", unique: true
    t.index ["created_by_id"], name: "index_questions_on_created_by_id"
    t.index ["difficulty"], name: "index_questions_on_difficulty"
    t.index ["section_id"], name: "index_questions_on_section_id"
    t.index ["status"], name: "index_questions_on_status"
    t.index ["subject_id"], name: "index_questions_on_subject_id"
    t.index ["tags"], name: "index_questions_on_tags", using: :gin
    t.index ["topic_id", "status"], name: "index_questions_on_topic_id_and_status"
    t.index ["topic_id"], name: "index_questions_on_topic_id"
  end

  create_table "responses", force: :cascade do |t|
    t.bigint "attempt_id", null: false
    t.bigint "exam_question_id", null: false
    t.text "selected_options", default: [], null: false, array: true
    t.decimal "numeric_value", precision: 20, scale: 6
    t.string "status", default: "not_visited", null: false
    t.integer "time_spent_seconds", default: 0, null: false
    t.bigint "client_seq", default: 0, null: false
    t.datetime "visited_at"
    t.datetime "answered_at"
    t.string "outcome"
    t.decimal "marks_awarded", precision: 8, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["attempt_id", "exam_question_id"], name: "index_responses_on_attempt_id_and_exam_question_id", unique: true
    t.index ["attempt_id"], name: "index_responses_on_attempt_id"
    t.index ["exam_question_id"], name: "index_responses_on_exam_question_id"
  end

  create_table "results", force: :cascade do |t|
    t.bigint "attempt_id", null: false
    t.bigint "exam_id", null: false
    t.bigint "student_id", null: false
    t.bigint "batch_id"
    t.bigint "location_id"
    t.decimal "score", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "max_score", precision: 10, scale: 2, default: "0.0", null: false
    t.integer "correct_count", default: 0, null: false
    t.integer "wrong_count", default: 0, null: false
    t.integer "partial_count", default: 0, null: false
    t.integer "unattempted_count", default: 0, null: false
    t.decimal "accuracy", precision: 6, scale: 2
    t.integer "time_taken_seconds"
    t.integer "rank_overall"
    t.integer "rank_location"
    t.integer "rank_batch"
    t.decimal "percentile", precision: 6, scale: 2
    t.jsonb "breakdown", default: {}, null: false
    t.datetime "evaluated_at"
    t.integer "evaluation_version", default: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["attempt_id"], name: "index_results_on_attempt_id", unique: true
    t.index ["batch_id"], name: "index_results_on_batch_id"
    t.index ["exam_id", "score"], name: "index_results_on_exam_id_and_score"
    t.index ["exam_id"], name: "index_results_on_exam_id"
    t.index ["location_id"], name: "index_results_on_location_id"
    t.index ["student_id"], name: "index_results_on_student_id"
  end

  create_table "sections", force: :cascade do |t|
    t.bigint "subject_id", null: false
    t.string "name", null: false
    t.boolean "is_default", default: false, null: false
    t.integer "position", default: 0, null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "grade_id", null: false
    t.index ["grade_id"], name: "index_sections_on_grade_id"
    t.index ["subject_id", "grade_id", "name"], name: "index_sections_on_subject_grade_and_name", unique: true
    t.index ["subject_id"], name: "index_sections_on_subject_id"
  end

  create_table "selection_rules", force: :cascade do |t|
    t.bigint "exam_id", null: false
    t.bigint "exam_part_id"
    t.integer "position", default: 0, null: false
    t.jsonb "config", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["exam_id"], name: "index_selection_rules_on_exam_id"
    t.index ["exam_part_id"], name: "index_selection_rules_on_exam_part_id"
  end

  create_table "student_profiles", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "batch_id"
    t.string "roll_number"
    t.date "date_of_birth"
    t.string "gender"
    t.string "parent_name"
    t.string "parent_mobile"
    t.string "parent_email"
    t.integer "extra_time_percent", default: 0, null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["batch_id"], name: "index_student_profiles_on_batch_id"
    t.index ["user_id"], name: "index_student_profiles_on_user_id", unique: true
  end

  create_table "subject_grades", force: :cascade do |t|
    t.bigint "subject_id", null: false
    t.bigint "grade_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["grade_id"], name: "index_subject_grades_on_grade_id"
    t.index ["subject_id", "grade_id"], name: "index_subject_grades_on_subject_id_and_grade_id", unique: true
    t.index ["subject_id"], name: "index_subject_grades_on_subject_id"
  end

  create_table "subjects", force: :cascade do |t|
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_subjects_on_lower_name", unique: true
  end

  create_table "target_exams", force: :cascade do |t|
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_target_exams_on_lower_name", unique: true
  end

  create_table "teacher_attendance_records", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.date "date", null: false
    t.string "status", null: false
    t.bigint "marked_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["marked_by_id"], name: "index_teacher_attendance_records_on_marked_by_id"
    t.index ["user_id", "date"], name: "index_teacher_attendance_records_on_user_id_and_date", unique: true
    t.index ["user_id"], name: "index_teacher_attendance_records_on_user_id"
  end

  create_table "teacher_subjects", force: :cascade do |t|
    t.bigint "teacher_id", null: false
    t.bigint "subject_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["subject_id"], name: "index_teacher_subjects_on_subject_id"
    t.index ["teacher_id", "subject_id"], name: "index_teacher_subjects_on_teacher_id_and_subject_id", unique: true
    t.index ["teacher_id"], name: "index_teacher_subjects_on_teacher_id"
  end

  create_table "teaching_assignments", force: :cascade do |t|
    t.bigint "teacher_id", null: false
    t.bigint "subject_id", null: false
    t.bigint "course_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "batch_id"
    t.index ["batch_id"], name: "index_teaching_assignments_on_batch_id"
    t.index ["course_id"], name: "index_teaching_assignments_on_course_id"
    t.index ["subject_id", "batch_id"], name: "index_teaching_assignments_one_teacher_per_batch", unique: true, where: "(batch_id IS NOT NULL)"
    t.index ["subject_id", "course_id"], name: "index_teaching_assignments_one_teacher_per_class", unique: true, where: "(batch_id IS NULL)"
    t.index ["subject_id"], name: "index_teaching_assignments_on_subject_id"
    t.index ["teacher_id"], name: "index_teaching_assignments_on_teacher_id"
  end

  create_table "topics", force: :cascade do |t|
    t.bigint "chapter_id", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chapter_id", "name"], name: "index_topics_on_chapter_id_and_name", unique: true
    t.index ["chapter_id"], name: "index_topics_on_chapter_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "role", null: false
    t.string "username", null: false
    t.string "password_digest", null: false
    t.string "name", null: false
    t.string "email"
    t.string "mobile"
    t.boolean "active", default: true, null: false
    t.boolean "must_change_password", default: false, null: false
    t.integer "failed_login_attempts", default: 0, null: false
    t.datetime "locked_until"
    t.datetime "last_login_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "also_teaches", default: false, null: false
    t.index "lower((username)::text)", name: "index_users_on_lower_username", unique: true
    t.index ["role"], name: "index_users_on_role"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "announcements", "users", column: "author_id"
  add_foreign_key "attempt_events", "attempts"
  add_foreign_key "attempts", "auth_sessions"
  add_foreign_key "attempts", "exams"
  add_foreign_key "attempts", "users", column: "student_id"
  add_foreign_key "attendance_records", "attendance_sessions"
  add_foreign_key "attendance_records", "users"
  add_foreign_key "attendance_sessions", "batches"
  add_foreign_key "attendance_sessions", "users", column: "taken_by_id"
  add_foreign_key "audit_logs", "users", column: "actor_id"
  add_foreign_key "auth_sessions", "users"
  add_foreign_key "batch_enrollments", "batches"
  add_foreign_key "batch_enrollments", "student_profiles"
  add_foreign_key "batch_subjects", "batches"
  add_foreign_key "batch_subjects", "subjects"
  add_foreign_key "batches", "courses"
  add_foreign_key "bookmarks", "exams"
  add_foreign_key "bookmarks", "questions"
  add_foreign_key "bookmarks", "users", column: "student_id"
  add_foreign_key "chapters", "sections"
  add_foreign_key "course_subjects", "courses"
  add_foreign_key "course_subjects", "subjects"
  add_foreign_key "courses", "grades"
  add_foreign_key "courses", "locations"
  add_foreign_key "device_tokens", "users"
  add_foreign_key "exam_assignments", "exams"
  add_foreign_key "exam_assignments", "locations"
  add_foreign_key "exam_grades", "exams"
  add_foreign_key "exam_grades", "grades"
  add_foreign_key "exam_parts", "exams"
  add_foreign_key "exam_parts", "subjects"
  add_foreign_key "exam_questions", "exam_parts"
  add_foreign_key "exam_questions", "exams"
  add_foreign_key "exam_questions", "question_versions"
  add_foreign_key "exam_questions", "questions"
  add_foreign_key "exam_students", "exams"
  add_foreign_key "exam_students", "users", column: "student_id"
  add_foreign_key "exam_templates", "users", column: "creator_id"
  add_foreign_key "exams", "chapters", column: "scope_chapter_id"
  add_foreign_key "exams", "sections", column: "scope_section_id"
  add_foreign_key "exams", "subjects", column: "scope_subject_id"
  add_foreign_key "exams", "target_exams"
  add_foreign_key "exams", "topics", column: "scope_topic_id"
  add_foreign_key "exams", "users", column: "creator_id"
  add_foreign_key "location_grades", "grades"
  add_foreign_key "location_grades", "locations"
  add_foreign_key "notifications", "users"
  add_foreign_key "objections", "exam_questions"
  add_foreign_key "objections", "users", column: "resolved_by_id"
  add_foreign_key "objections", "users", column: "student_id"
  add_foreign_key "question_downloads", "users"
  add_foreign_key "question_grades", "grades"
  add_foreign_key "question_grades", "questions"
  add_foreign_key "question_options", "question_versions"
  add_foreign_key "question_target_exams", "questions"
  add_foreign_key "question_target_exams", "target_exams"
  add_foreign_key "question_uploads", "users"
  add_foreign_key "question_versions", "questions"
  add_foreign_key "question_versions", "users", column: "created_by_id"
  add_foreign_key "questions", "chapters"
  add_foreign_key "questions", "question_versions", column: "current_version_id"
  add_foreign_key "questions", "sections"
  add_foreign_key "questions", "subjects"
  add_foreign_key "questions", "topics"
  add_foreign_key "questions", "users", column: "created_by_id"
  add_foreign_key "responses", "attempts"
  add_foreign_key "responses", "exam_questions"
  add_foreign_key "results", "attempts"
  add_foreign_key "results", "batches"
  add_foreign_key "results", "exams"
  add_foreign_key "results", "locations"
  add_foreign_key "results", "users", column: "student_id"
  add_foreign_key "sections", "grades"
  add_foreign_key "sections", "subjects"
  add_foreign_key "selection_rules", "exam_parts"
  add_foreign_key "selection_rules", "exams"
  add_foreign_key "student_profiles", "batches"
  add_foreign_key "student_profiles", "users"
  add_foreign_key "subject_grades", "grades"
  add_foreign_key "subject_grades", "subjects"
  add_foreign_key "teacher_attendance_records", "users"
  add_foreign_key "teacher_attendance_records", "users", column: "marked_by_id"
  add_foreign_key "teacher_subjects", "subjects"
  add_foreign_key "teacher_subjects", "users", column: "teacher_id"
  add_foreign_key "teaching_assignments", "batches"
  add_foreign_key "teaching_assignments", "courses"
  add_foreign_key "teaching_assignments", "subjects"
  add_foreign_key "teaching_assignments", "users", column: "teacher_id"
  add_foreign_key "topics", "chapters"
end
