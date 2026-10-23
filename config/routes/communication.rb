# Routes for the communication area (drawn inside namespace :api, :v1).
resources :notifications, only: :index do
  collection do
    get :unread_count
    post :read_all
  end
  member do
    post :read
  end
end

resources :announcements, only: %i[index show create update destroy]

resources :audit_logs, only: :index do
  collection do
    get :export
  end
end
