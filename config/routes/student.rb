# rubocop:disable Metrics/BlockLength -- this file lists every student endpoint; it runs one line over the limit
# Routes for the student area (drawn inside namespace :api, :v1).
# Student exam-taking engine, results, progress. All endpoints require a student token.
namespace :student do
  resources :exams, only: %i[index show] do
    post :start, on: :member
  end

  resources :attempts, only: :show do
    member do
      post :heartbeat
      post :pause
      post :resume
      post :events
      post :submit
    end
  end
  put 'attempts/:attempt_id/responses', to: 'responses#batch'
  put 'attempts/:attempt_id/responses/:exam_question_id', to: 'responses#update'

  get 'results', to: 'results#index'
  get 'results/:exam_id', to: 'results#show'
  get 'results/:exam_id/review', to: 'results#review'
  get 'results/:exam_id/rank_list', to: 'results#rank_list'
  get 'results/:exam_id/scorecard', to: 'results#scorecard', defaults: { format: 'pdf' }
  get 'results/:exam_id/summary', to: 'results#summary', defaults: { format: 'pdf' }
  get 'results/:exam_id/response_sheet', to: 'results#response_sheet', defaults: { format: 'pdf' }
  post 'results/:exam_id/objections', to: 'objections#create'

  get 'progress', to: 'progress#show'
  resources :bookmarks, only: %i[index create destroy]
  get 'practice/wrong_questions', to: 'practice#wrong_questions'
  resources :devices, only: :create # push tokens for alerts (Android FCM, web push)
end
# rubocop:enable Metrics/BlockLength
