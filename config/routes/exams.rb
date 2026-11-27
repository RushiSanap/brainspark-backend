# Routes for the exams area (drawn inside namespace :api, :v1).
# Exam builder: CRUD, parts, questions, selection engine, validation, assignment, publishing, templates.
resources :exams, only: %i[index show create update destroy] do
  member do
    post :clone
    post :cancel
    post :publish
    post :unpublish
    get :validation
    put :parts
    get :assignments, to: 'exam_assignments#show'
    put :assignments, to: 'exam_assignments#update'
    get :roster, to: 'exam_assignments#roster'
    post :roster_preview, to: 'exam_assignments#roster_preview'

    post 'selection/pool_preview', to: 'exam_selection#pool_preview', as: :selection_pool_preview
    post 'selection/generate', to: 'exam_selection#generate', as: :selection_generate
    post 'selection/regenerate', to: 'exam_selection#regenerate', as: :selection_regenerate
    get 'selection/summary', to: 'exam_selection#summary', as: :selection_summary
  end

  resources :questions, controller: 'exam_questions', only: %i[index create update destroy] do
    collection { patch :reorder }
    member do
      post :lock
      post :unlock
      post :replace
      put :key
    end
  end
end

resources :exam_templates, only: %i[index create update destroy]
