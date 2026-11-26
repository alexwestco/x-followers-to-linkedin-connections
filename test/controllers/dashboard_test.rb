require "test_helper"
class DashboardTest < ActionDispatch::IntegrationTest
  test "dashboard and API require owner authentication" do
    get "/linkedin-bridge/dashboard"
    assert_response :unauthorized
    get "/linkedin-bridge/api"
    assert_response :unauthorized
    assert_equal 0, User.count
  end

  test "owner can load dashboard and enable discovery by saving a username" do
    headers = {"Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials(ENV.fetch("APP_USERNAME"), ENV.fetch("APP_PASSWORD"))}
    get "/linkedin-bridge/dashboard", headers: headers
    assert_response :success
    assert_select "input[name=username][value='']"
    assert_select "a", text: /Community dashboard/, count: 0
    patch "/linkedin-bridge/api/account", params: {account: {x_username: "test_owner"}}, headers: headers, as: :json
    assert_response :success
    account = LinkedinBridgeAccount.sole
    assert account.discovery_enabled?
    assert_equal "test_owner", account.x_username
    assert_not account.sending_enabled?
  end

  test "runner requires pairing or its own bearer token" do
    post "/linkedin-bridge/runner/work", as: :json
    assert_response :unauthorized
  end
end
