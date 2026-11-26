Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true
  config.consider_all_requests_local = false
  config.public_file_server.enabled = true
  config.force_ssl = ENV["FORCE_SSL"] == "true"
  config.hosts << ENV["APP_HOST"] if ENV["APP_HOST"].present?
  config.log_level = :info
end
