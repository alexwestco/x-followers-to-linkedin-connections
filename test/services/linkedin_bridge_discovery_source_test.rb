require "test_helper"
require "minitest/mock"

class LinkedinBridgeDiscoverySourceTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  test "follower response preserves included pictures without separate photo calls" do
    user = create_test_user(email_address: "source@example.com")
    account = user.create_linkedin_bridge_account!(x_username: "owner")
    run = account.discovery_runs.create!(x_username: "owner", checked_on: Date.current)
    calls = []
    result = { body: { "code" => 200, "data" => { "status" => "ok", "followers_count" => 200, "more_users" => true, "followers" => [
      { "id" => "123", "username" => "Founder", "name" => "Test Founder", "avatarUrl" => "https://pbs.twimg.com/photo.jpg" }
    ], "next_cursor" => "next" } }, cost_usd: 0.001 }
    ENV.stub(:[], ->(key) { key == "TREG_TOKEN" ? "test-token" : nil }) do
      OutboundHttp.stub(:call, ->(**params) { calls << params; result }) do
        page = LinkedinBridgeDiscoverySource.new(run).followers
        assert_equal "founder", page[:items].sole["handle"]
        assert_equal "https://pbs.twimg.com/photo.jpg", page[:items].sole["image_url"]
        assert_equal "next", page[:cursor]
      end
    end
    assert_equal 1, calls.length
    assert_equal "0.001", calls.sole[:headers]["X-Treg-Route-Max-Cost"]
    assert_includes calls.sole[:url], "screen_name=owner"
    assert_nil calls.sole[:payload]
    assert_in_delta 0.001, run.reload.cost_usd.to_f
  end
  test "candidate lookup uses Google, retains evidence and filters non-profile links" do
    account = create_test_user(email_address: "google-source@example.com").create_linkedin_bridge_account!(x_username: "owner")
    run = account.discovery_runs.create!(x_username: "owner", checked_on: Date.current)
    calls = []
    result = {body: {"output" => {"data" => {"results" => [
      {"title" => "Test Founder - Example Studio | LinkedIn", "link" => "https://www.linkedin.com/in/testfounder", "snippet" => "Founder at Example Studio"},
      {"title" => "Other", "link" => "https://example.com"}
    ]}}}, cost_usd: 0.0009}
    ENV.stub(:[], ->(key) { key == "TREG_TOKEN" ? "test-token" : nil }) do
      OutboundHttp.stub(:call, ->(**params) { calls << params; result }) do
        candidate = LinkedinBridgeDiscoverySource.new(run).candidates({"name" => "Test Founder"}).sole
        assert_equal "Test Founder", candidate["name"]
        assert_equal "google", candidate["source"]
        assert_includes candidate["description"], "Example Studio"
      end
    end
    assert_equal "https://treg.to/call/anyapi.google.serp.organic", calls.sole[:url]
    assert_equal 'site:linkedin.com/in/ "Test Founder"', calls.sole[:payload][:query]
    assert_equal "0.0009", calls.sole[:headers]["X-Treg-Route-Max-Cost"]
  end

  test "later follower pages can reuse the scan's recorded audience size" do
    account = create_test_user(email_address: "count-source@example.com").create_linkedin_bridge_account!(x_username: "owner")
    run = account.discovery_runs.create!(x_username: "owner", checked_on: Date.current, expected_followers: 45000)
    result = {body: {"code" => 200, "data" => {"status" => "ok", "followers" => [{"user_id" => "123", "screen_name" => "founder"}], "more_users" => true, "next_cursor" => "next"}}, cost_usd: 0.001}
    ENV.stub(:[], ->(key) { key == "TREG_TOKEN" ? "test-token" : nil }) do
      OutboundHttp.stub(:call, result) do
        page = LinkedinBridgeDiscoverySource.new(run).followers(cursor: "previous")
        assert_equal 45000, page[:expected]
        assert_equal "123", page[:items].sole["id"]
      end
    end
  end

  test "first scan fetches the owner's audience size when the follower page omits it" do
    account = create_test_user(email_address: "first-source@example.com").create_linkedin_bridge_account!(x_username: "owner")
    run = account.discovery_runs.create!(x_username: "owner", checked_on: Date.current)
    calls = []
    OutboundHttp.stub(:call, ->(**params) {
      calls << params
      body = if params[:url].include?("anyapi.x.user.profile")
        {"output" => {"data" => {"username" => "owner", "followersCount" => 100}}}
      else
        {"code" => 200, "data" => {"status" => "ok", "followers" => [], "next_cursor" => "next"}}
      end
      {body: body, cost_usd: 0}
    }) do
      assert_equal 100, LinkedinBridgeDiscoverySource.new(run).followers[:expected]
    end
    assert_equal 100, run.reload.expected_followers
    assert_equal 2, calls.length
    assert_equal "0.0005", calls.last[:headers]["X-Treg-Route-Max-Cost"]
  end

end
