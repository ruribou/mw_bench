Rails.application.routes.draw do
  get "health", to: "health#show"
  get "wait", to: "waits#show"
  post "gacha", to: "gacha#create"
  get "ranking", to: "rankings#show"
  post "scores", to: "scores#create"
  get "users/:user_id/characters", to: "user_characters#index"
end
