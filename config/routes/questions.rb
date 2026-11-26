# Routes for the questions area (drawn inside namespace :api, :v1).
resources :questions, only: %i[index show create update destroy] do
  collection do
    get :facets
    get :tagging_queue
    post :bulk_update
    post :bulk_delete
    post :bank_pdf
    post :bulk_upload
    post :answer_key_import
    post :ocr_preview
    get :bulk_template
    post :bulk_import
  end
  member do
    get :versions
    get :preview
    get :duplicates
    post :ocr
    post :duplicate
    post :mark_ready
    post :flag_review
    post :archive
    post :unarchive
  end
end

# Bulk uploads kept for download: the history list, the sheet, the ZIP of images and a report of what each row became.
resources :question_uploads, only: %i[index] do
  member do
    get :sheet
    get :images
    get :report
  end
end

# Downloads of questions: spreadsheet + images (upload template format) or PDF, made in the background and kept for 30 days.
resources :question_downloads, only: %i[index create] do
  member do
    get :file
    post :retry
  end
end
