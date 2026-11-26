require "digest"
class ApplicationController < ActionController::Base
  before_action :authenticate_owner, unless: -> { is_a?(LinkedinBridgeRunnerController) }
  helper_method :dashboard_user, :current_user

  private

  def authenticate_owner
    username = ENV.fetch("APP_USERNAME")
    password = ENV.fetch("APP_PASSWORD")
    raise "Set a nonempty APP_USERNAME and APP_PASSWORD (at least 16 characters)" if username.empty? || password.length < 16
    authenticate_or_request_with_http_basic("Audience Port") do |user, pass|
      ActiveSupport::SecurityUtils.secure_compare(Digest::SHA256.hexdigest(user), Digest::SHA256.hexdigest(username)) &
        ActiveSupport::SecurityUtils.secure_compare(Digest::SHA256.hexdigest(pass), Digest::SHA256.hexdigest(password))
    end
  end

  def dashboard_user
    @dashboard_user ||= User.find_or_create_by!(email_address: "owner@localhost")
  end
  alias_method :current_user, :dashboard_user
end
