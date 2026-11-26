require "test_helper"
require "minitest/mock"

class LinkedinBridgeDailyDiscoveryTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  self.fixture_table_names = []

  setup do
    @account = create_test_user(email_address: "discovery@example.com").create_linkedin_bridge_account!(x_username: "owner", discovery_enabled: true)
  end

  def profile(id = "1", handle = "founder", bio: "Founder: https://www.linkedin.com/in/testfounder")
    {"id" => id, "handle" => handle, "name" => "Test Founder", "bio" => bio, "website" => "", "image_url" => "https://pbs.twimg.com/photo.jpg"}
  end

  def source(pages, hydrated: nil, candidates: [])
    fake = Object.new
    fake.define_singleton_method(:followers) { |cursor: nil| pages.respond_to?(:call) ? pages.call(cursor) : pages.shift }
    fake.define_singleton_method(:profile) { |_| hydrated }
    fake.define_singleton_method(:candidates) { |_| candidates }
    fake
  end

  def run_with(fake)
    LinkedinBridgeDailyDiscovery.stub(:configured?, true) do
      LinkedinBridgeDiscoverySource.stub(:new, fake) { LinkedinBridgeDailyDiscovery.call(@account.id) }
    end
  end

  def baseline
    @account.update!(snapshot_username: "owner", follower_snapshot_ids: ["1"], snapshot_completed_at: 25.hours.ago)
  end

  test "first complete snapshot saves IDs without researching historical followers" do
    fake = source([{items: [profile], cursor: "next"}, {items: [profile("2", "second")], cursor: nil}])
    fake.define_singleton_method(:profile) { |_| flunk "Baseline must not research" }
    run = run_with(fake)
    assert run.baseline?
    assert run.snapshot_complete?
    assert_equal "completed", run.status
    assert_equal ["1", "2"], @account.reload.follower_snapshot_ids
    assert_equal 0, run.profiles_checked
    assert_empty @account.invitations
    assert_empty @account.followers
    assert_empty run.snapshot_ids
    fake.define_singleton_method(:followers) { |**| flunk "No repeat before 24 hours" }
    assert_nil run_with(fake)
  end

  test "only newly detected IDs are matched and existing usernames may change" do
    baseline
    fake = source([{items: [profile("1", "renamed"), profile("2", "newperson")], cursor: nil}])
    run = run_with(fake)
    assert_not run.baseline?
    assert_equal 1, run.followers_found
    assert_equal 1, run.profiles_checked
    assert_equal 1, run.matches_found
    assert_equal "newperson", @account.invitations.sole.x_username
    assert_equal "queued", @account.invitations.sole.status
    assert_not @account.reload.sending_enabled?
  end

  test "failed and partial scans preserve the last complete snapshot and resume their cursor" do
    baseline
    pages = 0
    fake = source(->(cursor) {
      pages += 1
      {items: [profile((pages + 1).to_s, "person#{pages}")], cursor: "page#{pages}"}
    })
    assert_enqueued_with job: LinkedinBridgeDailyDiscoveryJob, args: [@account.id] do
      assert_equal "partial", run_with(fake).status
    end
    assert_equal 10, pages
    assert_equal ["1"], @account.reload.follower_snapshot_ids
    assert_empty @account.invitations
    fake.define_singleton_method(:followers) do |cursor: nil|
      raise "Lost cursor" unless cursor == "page10"
      {items: [], cursor: nil}
    end
    run = run_with(fake)
    assert_equal "completed", run.status
    assert_equal 10, run.followers_found
    assert_equal 10, @account.reload.follower_snapshot_ids.size
  end

  test "provider outages preserve progress and retry with backoff across days" do
    baseline
    calls = 0
    fake = source(->(_) { calls += 1; raise OutboundHttp::Error, "private detail" })
    assert_equal "failed", run_with(fake).status
    assert_nil run_with(fake)
    assert_equal 1, calls
    travel 31.seconds do
      assert_equal "failed", run_with(fake).status
      assert_nil run_with(fake)
    end
    travel 1.day do
      run = run_with(fake)
      assert_equal "failed", run.status
      assert_equal 1, @account.discovery_runs.count
      assert_equal 3, run.attempts
    end
    assert_equal ["1"], @account.reload.follower_snapshot_ids
    assert_equal "source_unavailable", @account.discovery_runs.sole.error_code
  end

  test "missing IDs cannot establish a baseline" do
    run = run_with(source([{items: [profile.merge("id" => "")], cursor: nil}]))
    assert_equal "failed", run.status
    assert_nil @account.reload.snapshot_completed_at
  end

  test "300 monthly checks stop research but still update the full follower snapshot" do
    baseline
    @account.followers.create!(owner_x_username: "owner", x_username: "checked", discovered_on: Date.current, checked_at: Time.current, status: "review")
    stub_const = LinkedinBridgeDailyDiscovery::PROFILE_LIMIT
    LinkedinBridgeDailyDiscovery.send(:remove_const, :PROFILE_LIMIT)
    LinkedinBridgeDailyDiscovery.const_set(:PROFILE_LIMIT, 1)
    run = run_with(source([{items: [profile("2", "newperson")], cursor: nil}]))
    assert_equal 0, run.profiles_checked
    assert_equal ["2"], @account.reload.follower_snapshot_ids
    assert_empty @account.invitations
  ensure
    LinkedinBridgeDailyDiscovery.send(:remove_const, :PROFILE_LIMIT)
    LinkedinBridgeDailyDiscovery.const_set(:PROFILE_LIMIT, stub_const)
  end

  test "a prematurely exhausted provider list cannot replace the baseline" do
    baseline
    run = run_with(source([{items: [profile("2", "newperson")], cursor: nil, expected: 100}]))
    assert_equal "failed", run.status
    assert_equal ["1"], @account.reload.follower_snapshot_ids
    assert_empty @account.invitations
  end

  test "the monthly match ceiling stops research at 100 matches without an admin bypass" do
    baseline
    now = Time.current
    rows = 99.times.map { |i| {linkedin_bridge_account_id: @account.id, owner_x_username: "owner", x_username: "matched#{i}", discovered_on: Date.current,
      status: "matched", checked_at: now, matched_at: now, created_at: now, updated_at: now} }
    LinkedinBridgeFollower.insert_all!(rows)
    run = run_with(source([{items: [profile("2", "newperson"), profile("3", "another")], cursor: nil}]))
    assert_equal 1, run.profiles_checked
    assert_equal 100, @account.followers.where(status: "matched").count
    assert_equal 1, @account.invitations.count
  end

  test "a plausible but premature terminal page must be confirmed by a fresh request" do
    pages = [
      {items: 99.times.map { |i| profile((i + 1).to_s, "person#{i}") }, cursor: "tail", expected: 100},
      {items: [], cursor: nil, expected: 100},
      {items: [profile("100", "lastperson")], cursor: nil, expected: 100}
    ]
    first = run_with(source(pages))
    assert_equal "confirming_end", first.error_code
    assert_nil @account.reload.snapshot_completed_at
    assert_equal 99, first.snapshot_ids.size
    assert_equal "tail", first.snapshot_cursor
    assert_nil run_with(source(->(_) { flunk "Must wait for confirmation" }))
    travel 31.seconds do
      confirmed = run_with(source(pages))
      assert_equal "completed", confirmed.status
      assert_equal 100, @account.reload.follower_snapshot_ids.size
      assert_includes @account.follower_snapshot_ids, "100"
      assert_empty @account.invitations
    end
  end

  test "successful pagination resets outage backoff before a later page fails" do
    baseline
    @account.discovery_runs.create!(x_username: "owner", checked_on: Date.current, status: "failed", attempts: 4,
      completed_at: 2.hours.ago, pages_checked: 1, snapshot_ids: ["1"], snapshot_cursor: "resume", baseline: false)
    calls = 0
    fake = source(->(_) {
      calls += 1
      raise OutboundHttp::Error if calls > 1
      {items: [profile("2", "newperson")], cursor: "next"}
    })
    run = run_with(fake)
    assert_equal "failed", run.status
    assert_equal 0, run.attempts
    assert_equal ["1", "2"], run.snapshot_ids
    assert_nil run_with(source(->(_) { flunk "Retry must wait" }))
    travel 31.seconds do
      assert_equal "completed", run_with(source([{items: [], cursor: nil}])).status
    end
  end

  test "Google matching requires name and independent brand evidence and rejects ambiguity" do
    x = profile(bio: "Founder at Example Studio")
    candidate = {"name"=>"Test Founder", "linkedinUrl"=>"https://linkedin.com/in/testfounder", "source"=>"google", "description"=>"Test Founder - Example Studio"}
    assert_equal 95, LinkedinBridgeFollowerMatch.from_candidates(x, [candidate])[:confidence]
    assert_nil LinkedinBridgeFollowerMatch.from_candidates(x, [candidate.merge("description"=>"Other company")])
    assert_nil LinkedinBridgeFollowerMatch.from_candidates(x, [candidate, candidate.merge("linkedinUrl"=>"https://linkedin.com/in/other")])
  end

  test "disabled accounts make no calls" do
    @account.update!(discovery_enabled: false)
    fake = source(->(_) { flunk "Disabled account must not scan" })
    assert_nil run_with(fake)
  end
end
