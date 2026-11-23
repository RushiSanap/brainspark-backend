# Routes for the results area (drawn inside namespace :api, :v1).

# --- analytics --- (admin/teacher analytics, live monitoring, objections; owned by the analytics area)
get 'exams/:exam_id/analytics/summary', to: 'analytics_summary#show', as: :staff_analytics_summary
get 'exams/:exam_id/analytics/breakdown', to: 'analytics_breakdown#show', as: :staff_analytics_breakdown
get 'exams/:exam_id/analytics/questions/:exam_question_id/students', to: 'analytics_questions#students',
    as: :staff_analytics_question_students
get 'exams/:exam_id/analytics/rank_list', to: 'analytics_rank_list#index', as: :staff_analytics_rank_list
get 'analytics/batches/:batch_id', to: 'analytics_batches#show', as: :staff_analytics_batch
get 'analytics/heatmap', to: 'analytics_heatmap#show', as: :staff_analytics_heatmap
get 'analytics/students/:student_id', to: 'analytics_students#show', as: :staff_analytics_student
get 'analytics/students/:student_id/progress', to: 'analytics_students#progress', as: :staff_analytics_student_progress
get 'analytics/students/:student_id/tree', to: 'analytics_students#tree', as: :staff_analytics_student_tree
get 'analytics/students/:student_id/subjects', to: 'analytics_students#subjects', as: :staff_analytics_student_subjects
get 'analytics/students/:student_id/exams/:exam_id', to: 'analytics_students#exam', as: :staff_analytics_student_exam
get 'analytics/students/:student_id/exams/:exam_id/questions', to: 'analytics_students#questions', as: :staff_analytics_student_questions
get 'analytics/students/:student_id/exams/:exam_id/questions/:exam_question_id', to: 'analytics_students#question',
    as: :staff_analytics_student_question
get 'analytics/attendance', to: 'analytics_attendance#show', as: :staff_analytics_attendance

get 'exams/:exam_id/monitor', to: 'monitoring#show', as: :staff_exam_monitor
post 'exams/:exam_id/messages', to: 'monitoring#message', as: :staff_exam_messages
post 'exams/:exam_id/students/:student_id/grant_time', to: 'monitoring_actions#grant_time', as: :staff_grant_time
post 'exams/:exam_id/students/:student_id/force_submit', to: 'monitoring_actions#force_submit', as: :staff_force_submit
post 'exams/:exam_id/students/:student_id/allow_reentry', to: 'monitoring_actions#allow_reentry', as: :staff_allow_reentry
post 'exams/:exam_id/students/:student_id/retest', to: 'monitoring_actions#retest', as: :staff_retest

get 'exams/:exam_id/objections', to: 'objections#index', as: :staff_exam_objections
post 'objections/:id/resolve', to: 'objections#resolve', as: :staff_resolve_objection
post 'exams/:exam_id/questions/:exam_question_id/key', to: 'objections#key', as: :staff_exam_question_key
# --- end analytics ---

# --- student engine --- (result publishing for admin / teacher; owned by the student engine area)
post 'exams/:exam_id/results/publish', to: 'results_publishing#publish', as: :staff_results_publish
post 'exams/:exam_id/results/unpublish', to: 'results_publishing#unpublish', as: :staff_results_unpublish
post 'exams/:exam_id/results/reevaluate', to: 'results_publishing#reevaluate', as: :staff_results_reevaluate
# --- end student engine ---
