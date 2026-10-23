scope :auth, controller: :auth, as: :auth do
  post :login
  delete :logout
  get :me
  post :change_password
end
