Rails.application.routes.draw do
  get "/up", to: "rails/health#show"
  resources :requests, only: %i[create show], constraints: { id: /[0-9]+/ }
end
