# Routes for the taxonomy area (drawn inside namespace :api, :v1).
get 'taxonomy/tree', to: 'taxonomy#tree'

%i[subjects sections chapters topics].each do |resource|
  resources resource, only: %i[index show create update destroy] do
    member do
      post :archive
      post :unarchive
      post :copy_class if resource == :subjects
    end
    collection { post :reorder }
  end
end

resources :target_exams, only: %i[index show create update destroy] do
  collection { post :reorder }
end
