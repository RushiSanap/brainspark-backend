Rails.application.routes.draw do
  get '/up', to: ->(_env) { [200, { 'Content-Type' => 'text/plain' }, ['ok']] }

  namespace :api do
    namespace :v1 do
      # Each area owns its route file in config/routes/. Add routes there, not here.
      draw :auth
      draw :organisation
      draw :taxonomy
      draw :questions
      draw :exams
      draw :student
      draw :results
      draw :attendance
      draw :communication
    end
  end
end
