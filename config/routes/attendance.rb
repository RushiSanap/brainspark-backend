# Attendance registers (drawn inside namespace :api, :v1).
scope 'attendance', controller: 'attendance' do
  get 'students', action: :students
  put 'students', action: :save_students
  get 'teachers', action: :teachers
  get 'export', action: :export
  put 'teachers', action: :save_teachers
  get 'students/:student_id/report', action: :student_report
end
