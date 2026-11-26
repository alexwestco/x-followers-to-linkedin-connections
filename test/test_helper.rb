ENV["RAILS_ENV"] ||= "test"
ENV["APP_USERNAME"] ||= "test-owner"
ENV["APP_PASSWORD"] ||= "test-password-123456789"
ENV["TREG_TOKEN"] = "test-token-not-a-real-key"
require_relative "../config/environment"
require "rails/test_help"
require "minitest/mock"
class ActiveSupport::TestCase
  self.use_transactional_tests = true
  def create_test_user(**attributes)
    User.create!(**attributes.slice(:email_address))
  end
end
