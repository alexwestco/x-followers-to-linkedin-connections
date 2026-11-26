Rails.application.routes.draw do
  root to: "welcome#linkedin_bridge_dashboard", as: :linkedin_bridge
  get "linkedin-bridge/dashboard", to: "welcome#linkedin_bridge_dashboard", as: :linkedin_bridge_dashboard
  post "linkedin-bridge/api/pairing", to: "linkedin_bridge#pairing"
  post "linkedin-bridge/api/disconnect", to: "linkedin_bridge#disconnect"
  patch "linkedin-bridge/api/sending", to: "linkedin_bridge#sending"
  post "linkedin-bridge/runner/pair", to: "linkedin_bridge_runner#pair"
  post "linkedin-bridge/runner/heartbeat", to: "linkedin_bridge_runner#heartbeat"
  post "linkedin-bridge/runner/work", to: "linkedin_bridge_runner#work"
  post "linkedin-bridge/runner/invitations/:id/start", to: "linkedin_bridge_runner#start"
  post "linkedin-bridge/runner/invitations/:id/complete", to: "linkedin_bridge_runner#complete"
  match "linkedin-bridge/runner/*path", to: "linkedin_bridge_runner#preflight", via: :options
  get "linkedin-bridge/api", to: "linkedin_bridge#show"
  patch "linkedin-bridge/api/account", to: "linkedin_bridge#update"
  post "linkedin-bridge/api/extension-download", to: "linkedin_bridge#extension_download"
  post "linkedin-bridge/api/invitations", to: "linkedin_bridge#create_invitation"
  patch "linkedin-bridge/api/invitations/:id", to: "linkedin_bridge#update_invitation"
end
