# Routes for the organisation area (drawn inside namespace :api, :v1).
resources :grades, only: :index
resources :locations, only: %i[index show create update destroy]
# A class (grade) at a location is stored as a Course; the API calls it a class.
resources :courses, path: 'classes', only: %i[index show create update destroy]
resources :batches, only: %i[index show create update destroy]

resources :users, only: %i[index show create update destroy] do
  collection do
    get :bulk_upload_template
    post :bulk_upload
    post :credential_sheet
  end
  member do
    post :reset_password
    get :enrollments
  end
end

get 'students', to: 'students#index'
get 'students/facets', to: 'students#facets'
post 'students/move', to: 'students#move'
post 'students/promote', to: 'students#promote'
get 'teachers', to: 'teachers#index'
delete 'teachers/:id', to: 'teachers#destroy'
put 'teachers/:id/assignments', to: 'teachers#assignments'
get 'teaching_assignments', to: 'teaching_assignments#index'
post 'teaching_assignments', to: 'teaching_assignments#create'

get 'dashboard/admin', to: 'dashboard#admin'
get 'dashboard/teacher', to: 'dashboard#teacher'
